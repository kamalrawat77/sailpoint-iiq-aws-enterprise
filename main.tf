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
  subnet_id     = "subnet-0f568fcf7350eeb3f"
  sg_id         = "sg-0f3ea632ae62ff4f6"
  ubuntu_ami_id = "ami-064e9f551eeaee19a"
  ec2_principal = join(".", ["ec2", "amazonaws.com"])

  rendered_user_data = templatefile("${path.module}/scripts/bootstrap-iiq.sh", {
    aws_region  = var.aws_region
    s3_bucket   = var.s3_bucket_name
    db_password = var.db_password
  })
}

# 1. IAM Role & Instance Profile (S3 + Browser Session Manager)
resource "aws_iam_role" "iiq_ec2_role" {
  name = "iiq-90-demo-ec2-role"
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
  name = "iiq-90-s3-policy"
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
  name = "iiq-90-demo-profile"
  role = aws_iam_role.iiq_ec2_role.name
}

# 2. Direct EC2 Launch & Destroy (Bypasses DescribeImages, LaunchTemplates, & CloudFormation)
resource "terraform_data" "iiq_ec2_instance" {
  depends_on = [
    aws_iam_instance_profile.iiq_profile,
    aws_iam_role_policy_attachment.ssm_core,
    aws_iam_role_policy.iiq_app_policy
  ]

  input = {
    region        = var.aws_region
    ami_id        = local.ubuntu_ami_id
    subnet_id     = local.subnet_id
    sg_id         = local.sg_id
    profile_name  = aws_iam_instance_profile.iiq_profile.name
    instance_type = "m7i-flex.large"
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
        --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=iiq-90-demo-server}]' \
        --user-data file:///tmp/iiq-userdata.sh \
        --query 'Instances[0].InstanceId' \
        --output text)

      echo "$INSTANCE_ID" > "${path.module}/.iiq_instance_id"
      rm -f /tmp/iiq-userdata.sh
      echo "Launched EC2 Instance: $INSTANCE_ID"
    EOT
  }

  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      if [ -f "${path.module}/.iiq_instance_id" ]; then
        INSTANCE_ID=$(cat "${path.module}/.iiq_instance_id")
        aws ec2 terminate-instances --region "${self.input.region}" --instance-ids "$INSTANCE_ID" || true
        rm -f "${path.module}/.iiq_instance_id"
        echo "Terminated EC2 Instance: $INSTANCE_ID"
      fi
    EOT
  }
}
