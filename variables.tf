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
