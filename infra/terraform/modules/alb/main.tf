# ALB Module - Application Load Balancer for UI Service Traffic
# Uses PUBLIC subnets from VPC module, routes traffic to ECS task IPs

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where ALB should be deployed"
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnet IDs for ALB deployment (required for internet-facing)"
  type        = list(string)
}

resource "aws_lb" "app_alb" {
  name               = "${var.environment_name}-app-alb"
  internal           = false # Internet-facing
  load_balancer_type = "application"

  security_groups = [aws_security_group.alb.id]
  subnets         = var.public_subnet_ids

  enable_deletion_protection = false

  tags = merge({
    Name        = var.environment_name
    ManagedBy   = "terraform"
    Application = "retail-store"
  }, {})
}

resource "aws_lb_target_group" "web_app" {
  name     = "${var.environment_name}-ui-tg" # Changed to UI for single service
  port     = 80
  protocol = "HTTP"

  vpc_id      = var.vpc_id
  target_type = "ip" # Fargate requires IP-based targets

  health_check {
    path                = "/"
    protocol            = "HTTP"
    interval_seconds    = 30
    timeout_seconds     = 5
    healthy_threshold   = 2
    unhealthy_threshold = 10
    success_codes       = "2XX,3XX"

  }

}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app_alb.arn

  port     = 80
  protocol = "HTTP"

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web_app.arn

  }
}

resource "aws_security_group" "alb" {
  name        = "${var.environment_name}-alb-sg"
  description = "Security group for ALB - allows HTTP/HTTPS from internet"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP traffic from internet"
    from_port   = 80
    to_port     = 80
    protocol    = "TCP"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

output "alb_dns_name" {
  description = "ALB DNS name (accessible via internet)"
  value       = aws_lb.app_alb.dns_name

}

output "alb_arn" {
  description = "ALB ARN for service targeting"
  value       = aws_lb.app_alb.arn

}

output "target_group_arn" {
  description = "Target group ARN for ECS services"
  value       = aws_lb_target_group.web_app.arn

}
