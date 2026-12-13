variable "environment" {
  description = "Deployment environment name (dev or prod)"
  type        = string
  default     = "dev"
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

variable "aws_account_id" {
  description = "12-digit AWS Account ID (used for Conjur authn-iam host mapping & IAM ARNs)"
  type        = string
}

variable "s3_bucket_name" {
  description = "Private S3 bucket holding base WARs, JDBC drivers, and Conjur policies"
  type        = string
}

variable "my_ip_cidr" {
  description = "Allowed client IPv4 CIDR block"
  type        = string
}

variable "db_password" {
  description = "Bootstrap database password"
  type        = string
  sensitive   = true
  default     = "SailPointIIQ90Lab!"
}

# --- Dev / Free-Tier Sandbox Parameters (Used when enable_enterprise_ha = false) ---
variable "demo_subnet_id" {
  description = "Existing public Subnet ID in Free Tier / Sandbox account"
  type        = string
  default     = ""
}

variable "demo_sg_id" {
  description = "Existing Security Group ID in Free Tier / Sandbox account"
  type        = string
  default     = ""
}

variable "demo_ami_id" {
  description = "Ubuntu 24.04 AMI ID for the target region"
  type        = string
  default     = ""
}

variable "demo_instance_type" {
  description = "Free-tier-eligible EC2 instance type (e.g., m7i-flex.large)"
  type        = string
  default     = "m7i-flex.large"
}

# --- Enterprise Multi-AZ Parameters (Used when enable_enterprise_ha = true) ---
variable "enable_enterprise_ha" {
  description = "Set true for Multi-AZ VPC, ALB, RDS PostgreSQL 17, and UI/Task Auto Scaling"
  type        = bool
  default     = false
}

variable "enterprise_golden_ami_id" {
  description = "Pre-baked Packer Golden AMI ID for enterprise UI and Task ASGs"
  type        = string
  default     = ""
}
