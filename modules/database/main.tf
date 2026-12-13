variable "isolated_db_subnet_ids" { type = list(string) }
variable "db_sg_id" { type = string }
variable "db_password" {
  type      = string
  sensitive = true
}
variable "db_instance_class" { type = string }

resource "aws_kms_key" "iiq_db_kms" {
  description             = "Customer-managed KMS key for IIQ 9.0 RDS & Secrets encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

resource "aws_secretsmanager_secret" "db_creds" {
  name       = "iiq/enterprise/db-creds"
  kms_key_id = aws_kms_key.iiq_db_kms.arn
}

resource "aws_secretsmanager_secret_version" "db_creds_val" {
  secret_id = aws_secretsmanager_secret.db_creds.id
  secret_string = jsonencode({
    username = "identityiq"
    password = var.db_password
    dbname   = "identityiq"
  })
}

resource "aws_db_subnet_group" "iiq" {
  name       = "iiq-90-enterprise-db-subnets"
  subnet_ids = var.isolated_db_subnet_ids
}

resource "aws_db_instance" "primary" {
  identifier              = "iiq-90-postgres-primary"
  engine                  = "postgres"
  engine_version          = "17.2"
  instance_class          = var.db_instance_class
  allocated_storage       = 100
  max_allocated_storage   = 500
  storage_type            = "gp3"
  iops                    = 6000
  storage_encrypted       = true
  kms_key_id              = aws_kms_key.iiq_db_kms.arn
  db_name                 = "identityiq"
  username                = "identityiq"
  password                = var.db_password
  db_subnet_group_name    = aws_db_subnet_group.iiq.name
  vpc_security_group_ids  = [var.db_sg_id]
  multi_az                = true
  backup_retention_period = 14
  deletion_protection     = true
  skip_final_snapshot     = false
  final_snapshot_identifier = "iiq-90-postgres-final-snapshot"
}

resource "aws_db_instance" "reporting_replica" {
  identifier             = "iiq-90-postgres-read-replica"
  replicate_source_db    = aws_db_instance.primary.identifier
  instance_class         = var.db_instance_class
  storage_encrypted      = true
  kms_key_id             = aws_kms_key.iiq_db_kms.arn
  vpc_security_group_ids = [var.db_sg_id]
  multi_az               = false
  skip_final_snapshot    = true
}

output "primary_endpoint" { value = aws_db_instance.primary.endpoint }
output "replica_endpoint" { value = aws_db_instance.reporting_replica.endpoint }
output "secret_arn" { value = aws_secretsmanager_secret.db_creds.arn }
