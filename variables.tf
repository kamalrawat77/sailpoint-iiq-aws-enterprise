variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-west-2"
}

variable "s3_bucket_name" {
  description = "Persistent S3 bucket holding identityiq.war and compose files"
  type        = string
  default     = "kamal-iiq-artifacts-2026"
}

variable "my_ip_cidr" {
  description = "Your laptop public IPv4 in CIDR notation (e.g., 203.0.113.10/32)"
  type        = string
}

variable "db_password" {
  description = "PostgreSQL password stored in AWS Secrets Manager"
  type        = string
  sensitive   = true
  default     = "SailPointIIQ90Lab!"
}

variable "enable_enterprise_ha" {
  description = "Toggle between low-cost single-node demo (false) and Multi-AZ enterprise scale-out (true)"
  type        = bool
  default     = false
}

variable "enterprise_golden_ami_id" {
  description = "Pre-baked Packer Golden AMI ID for enterprise UI and Task ASGs"
  type        = string
  default     = "ami-064e9f551eeaee19a"
}
