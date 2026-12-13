variable "vpc_cidr" { type = string }
variable "azs" { type = list(string) }
variable "allowed_cidr" { type = string }

resource "aws_vpc" "enterprise" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "iiq-90-enterprise-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.enterprise.id
  tags   = { Name = "iiq-90-enterprise-igw" }
}

# Public Subnets (ALB + NAT Gateways)
resource "aws_subnet" "public" {
  count                   = length(var.azs)
  vpc_id                  = aws_vpc.enterprise.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 1)
  availability_zone       = var.azs[count.index]
  map_public_ip_on_launch = true
  tags                    = { Name = "iiq-90-public-${var.azs[count.index]}" }
}

# Private App Subnets (UI & Task EC2 Auto Scaling Groups)
resource "aws_subnet" "private_app" {
  count             = length(var.azs)
  vpc_id            = aws_vpc.enterprise.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 11)
  availability_zone = var.azs[count.index]
  tags              = { Name = "iiq-90-private-app-${var.azs[count.index]}" }
}

# Isolated DB Subnets (Multi-AZ RDS PostgreSQL 17)
resource "aws_subnet" "isolated_db" {
  count             = length(var.azs)
  vpc_id            = aws_vpc.enterprise.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, count.index + 21)
  availability_zone = var.azs[count.index]
  tags              = { Name = "iiq-90-isolated-db-${var.azs[count.index]}" }
}

resource "aws_eip" "nat" {
  count  = length(var.azs)
  domain = "vpc"
}

resource "aws_nat_gateway" "nat" {
  count         = length(var.azs)
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id
  tags          = { Name = "iiq-90-nat-${var.azs[count.index]}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.enterprise.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}

resource "aws_route_table_association" "public" {
  count          = length(var.azs)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  count  = length(var.azs)
  vpc_id = aws_vpc.enterprise.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat[count.index].id
  }
}

resource "aws_route_table_association" "private" {
  count          = length(var.azs)
  subnet_id      = aws_subnet.private_app[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}

# Tiered Security Groups (ALB -> App -> RDS)
resource "aws_security_group" "alb" {
  name        = "iiq-90-alb-sg"
  description = "Allow HTTPS ingress to ALB"
  vpc_id      = aws_vpc.enterprise.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.allowed_cidr]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "app" {
  name        = "iiq-90-app-sg"
  description = "Allow Tomcat 8080 only from ALB"
  vpc_id      = aws_vpc.enterprise.id

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "db" {
  name        = "iiq-90-db-sg"
  description = "Allow PostgreSQL 5432 only from App Tier"
  vpc_id      = aws_vpc.enterprise.id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.app.id]
  }
}

output "vpc_id" { value = aws_vpc.enterprise.id }
output "public_subnet_ids" { value = aws_subnet.public[*].id }
output "private_app_subnet_ids" { value = aws_subnet.private_app[*].id }
output "isolated_db_subnet_ids" { value = aws_subnet.isolated_db[*].id }
output "alb_sg_id" { value = aws_security_group.alb.id }
output "app_sg_id" { value = aws_security_group.app.id }
output "db_sg_id" { value = aws_security_group.db.id }
