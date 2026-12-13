terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

locals {
  ec2_principal = join(".", ["ec2", "amazonaws.com"])
  role_name     = "iiq-90-${var.environment}-ec2-role"
  profile_name  = "iiq-90-${var.environment}-profile"
  instance_name = "iiq-90-${var.environment}-server"

  rendered_user_data = templatefile("${path.module}/scripts/bootstrap-iiq.sh", {
    aws_region     = var.aws_region
    aws_account_id = var.aws_account_id
    s3_bucket      = var.s3_bucket_name
    db_password    = var.db_password
  })
}

# 1. IAM Role & Instance Profile (Keyless S3, SSM Session Manager & Conjur authn-iam)
resource "aws_iam_role" "iiq_ec2_role" {
  name = local.role_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = local.ec2_principal }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.iiq_ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "iiq_app_policy" {
  name = "iiq-90-${var.environment}-s3-policy"
  role = aws_iam_role.iiq_ec2_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:ListBucket"]
        Resource = [
          "arn:aws:s3:::${var.s3_bucket_name}",
          "arn:aws:s3:::${var.s3_bucket_name}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "iiq_profile" {
  name = local.profile_name
  role = aws_iam_role.iiq_ec2_role.name
}

# ==============================================================================
# MODE A: DEV / SANDBOX SINGLE-NODE STACK (enable_enterprise_ha = false)
# ==============================================================================
resource "terraform_data" "iiq_demo_instance" {
  count = var.enable_enterprise_ha ? 0 : 1

  depends_on = [
    aws_iam_instance_profile.iiq_profile,
    aws_iam_role_policy_attachment.ssm_core,
    aws_iam_role_policy.iiq_app_policy
  ]

  input = {
    region        = var.aws_region
    ami_id        = var.demo_ami_id
    subnet_id     = var.demo_subnet_id
    sg_id         = var.demo_sg_id
    profile_name  = aws_iam_instance_profile.iiq_profile.name
    instance_type = var.demo_instance_type
    instance_name = local.instance_name
  }

  provisioner "local-exec" {
    command = <<-EOT
      cat << 'USERDATA' > /tmp/iiq-userdata.sh
${local.rendered_user_data}
USERDATA

      INSTANCE_ID=$(aws ec2 run-instances \
        --region "${self.input.region}" \
        --image-id "${self.input.ami_id}" \
        --instance-type "${self.input.instance_type}" \
        --subnet-id "${self.input.subnet_id}" \
        --security-group-ids "${self.input.sg_id}" \
        --associate-public-ip-address \
        --iam-instance-profile Name="${self.input.profile_name}" \
        --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":30,"VolumeType":"gp3"}}]' \
        --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=${self.input.instance_name}}]' \
        --user-data file:///tmp/iiq-userdata.sh \
        --query 'Instances[0].InstanceId' \
        --output text)

      echo "$INSTANCE_ID" > "${path.module}/.iiq_instance_id"
      rm -f /tmp/iiq-userdata.sh
    EOT
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      if [ -f "${path.module}/.iiq_instance_id" ]; then
        INSTANCE_ID=$(cat "${path.module}/.iiq_instance_id")
        aws ec2 terminate-instances --region "${self.input.region}" --instance-ids "$INSTANCE_ID" || true
        rm -f "${path.module}/.iiq_instance_id"
      fi
    EOT
  }
}

# ==============================================================================
# MODE B: ENTERPRISE MULTI-AZ SCALE-OUT STACK (enable_enterprise_ha = true)
# ==============================================================================
module "enterprise_network" {
  count        = var.enable_enterprise_ha ? 1 : 0
  source       = "./modules/network"
  vpc_cidr     = "10.20.0.0/16"
  azs          = ["${var.aws_region}a", "${var.aws_region}b"]
  allowed_cidr = var.my_ip_cidr
}

module "enterprise_database" {
  count                  = var.enable_enterprise_ha ? 1 : 0
  source                 = "./modules/database"
  isolated_db_subnet_ids = module.enterprise_network[0].isolated_db_subnet_ids
  db_sg_id               = module.enterprise_network[0].db_sg_id
  db_password            = var.db_password
  db_instance_class      = "db.r6i.large"
}

module "enterprise_compute" {
  count                     = var.enable_enterprise_ha ? 1 : 0
  source                    = "./modules/compute"
  vpc_id                    = module.enterprise_network[0].vpc_id
  public_subnet_ids         = module.enterprise_network[0].public_subnet_ids
  private_app_subnet_ids    = module.enterprise_network[0].private_app_subnet_ids
  alb_sg_id                 = module.enterprise_network[0].alb_sg_id
  app_sg_id                 = module.enterprise_network[0].app_sg_id
  iam_instance_profile_name = aws_iam_instance_profile.iiq_profile.name
  golden_ami_id             = var.enterprise_golden_ami_id
  ui_instance_type          = "r6i.large"
  task_instance_type        = "c6i.xlarge"
  ui_min_size               = 2
  ui_max_size               = 4
  task_desired_capacity     = 2
}
