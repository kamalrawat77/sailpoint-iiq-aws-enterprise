variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "private_app_subnet_ids" { type = list(string) }
variable "alb_sg_id" { type = string }
variable "app_sg_id" { type = string }
variable "iam_instance_profile_name" { type = string }
variable "golden_ami_id" { type = string }
variable "ui_instance_type" { type = string }
variable "task_instance_type" { type = string }
variable "ui_min_size" { type = number }
variable "ui_max_size" { type = number }
variable "task_desired_capacity" { type = number }

# Shared EFS for CSV Connectors & Report Exports
resource "aws_efs_file_system" "iiq_shared" {
  creation_token = "iiq-90-shared-storage"
  encrypted      = true
  tags           = { Name = "iiq-90-enterprise-efs" }
}

resource "aws_efs_mount_target" "iiq_shared" {
  count           = length(var.private_app_subnet_ids)
  file_system_id  = aws_efs_file_system.iiq_shared.id
  subnet_id       = var.private_app_subnet_ids[count.index]
  security_groups = [var.app_sg_id]
}

# Application Load Balancer with Duration-Based Sticky Sessions
resource "aws_lb" "iiq_alb" {
  name               = "iiq-90-enterprise-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.alb_sg_id]
  subnets            = var.public_subnet_ids
}

resource "aws_lb_target_group" "iiq_ui_tg" {
  name     = "iiq-90-ui-tg"
  port     = 8080
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  stickiness {
    type            = "lb_cookie"
    cookie_duration = 3600
    enabled         = true
  }

  health_check {
    path                = "/identityiq/login.jsf"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 30
  }
}

resource "aws_lb_listener" "http_forward" {
  load_balancer_arn = aws_lb.iiq_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.iiq_ui_tg.arn
  }
}

# UI Launch Template & Auto Scaling Group (Quartz Scheduler Disabled)
resource "aws_launch_template" "ui" {
  name_prefix   = "iiq-90-ui-"
  image_id      = var.golden_ami_id
  instance_type = var.ui_instance_type

  iam_instance_profile { name = var.iam_instance_profile_name }
  vpc_security_group_ids = [var.app_sg_id]

  user_data = base64encode(<<-EOT
    #!/bin/bash
    echo 'export JAVA_OPTS="-Xms4g -Xmx6g -XX:+UseG1GC -Diiq.scheduler.enabled=false"' >> /opt/tomcat/bin/setenv.sh
    systemctl restart tomcat
  EOT
  )
}

resource "aws_autoscaling_group" "ui_asg" {
  name                = "iiq-90-ui-asg"
  min_size            = var.ui_min_size
  max_size            = var.ui_max_size
  desired_capacity    = var.ui_min_size
  vpc_zone_identifier = var.private_app_subnet_ids
  target_group_arns   = [aws_lb_target_group.iiq_ui_tg.arn]

  launch_template {
    id      = aws_launch_template.ui.id
    version = "$Latest"
  }
}

# Task Launch Template & Auto Scaling Group (Detached from ALB, Dedicated Quartz)
resource "aws_launch_template" "task" {
  name_prefix   = "iiq-90-task-"
  image_id      = var.golden_ami_id
  instance_type = var.task_instance_type

  iam_instance_profile { name = var.iam_instance_profile_name }
  vpc_security_group_ids = [var.app_sg_id]

  user_data = base64encode(<<-EOT
    #!/bin/bash
    echo 'export JAVA_OPTS="-Xms6g -Xmx10g -XX:+UseG1GC -Diiq.scheduler.enabled=true"' >> /opt/tomcat/bin/setenv.sh
    systemctl restart tomcat
  EOT
  )
}

resource "aws_autoscaling_group" "task_asg" {
  name                = "iiq-90-task-asg"
  min_size            = var.task_desired_capacity
  max_size            = var.task_desired_capacity * 2
  desired_capacity    = var.task_desired_capacity
  vpc_zone_identifier = var.private_app_subnet_ids

  launch_template {
    id      = aws_launch_template.task.id
    version = "$Latest"
  }
}

output "alb_dns_name" { value = aws_lb.iiq_alb.dns_name }
