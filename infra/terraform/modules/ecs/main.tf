# ECS Fargate Module - Cluster, IAM roles, CloudWatch log group, SG, task & service

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for Fargate tasks"
  type        = list(string)
}

variable "container_insights_setting" {
  description = "ECS Container Insights setting (enhanced or disabled)"
  type        = string
  default     = "disabled"
}

variable "service_name" {
  description = "ECS service and container name"
  type        = string
  default     = "ui-service"
}

variable "container_image" {
  description = "Container image URI"
  type        = string
  default     = null
}

variable "environment_vars" {
  description = "Map of environment variables for the container"
  type        = map(string)
  default     = {}
}

variable "healthcheck_path" {
  description = "HTTP path for container health checks"
  type        = string
  default     = "/"
}

variable "desired_count" {
  description = "Desired number of Fargate tasks"
  type        = number
  default     = 1
}

variable "target_group_arn" {
  description = "Optional ALB target group ARN to attach ECS service"
  type        = string
  default     = null
}

variable "alb_security_group_id" {
  description = "Optional ALB security group ID allowed to reach ECS tasks"
  type        = string
  default     = null
}

variable "dynamodb_table_arn" {
  description = "DynamoDB carts table ARN"
  type        = string
  default     = "*"
}

data "aws_region" "current" {}

resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.environment_name}"
  retention_in_days = 7

  tags = {
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

resource "aws_ecs_cluster" "main" {
  name = "${var.environment_name}-cluster"

  setting {
    name  = "containerInsights"
    value = var.container_insights_setting
  }

  tags = {
    Name        = "${var.environment_name}-cluster"
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

resource "aws_iam_role" "ecs_execution_role" {
  name = "${var.environment_name}-ecs-exec-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution_policy" {
  role       = aws_iam_role.ecs_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "ecs_task_role" {
  name = "${var.environment_name}-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_policy" "ecs_database_access" {
  name = "${var.environment_name}-ecs-dynamodb-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:UpdateItem",
        "dynamodb:DeleteItem",
        "dynamodb:Query",
        "dynamodb:Scan"
      ]
      Resource = [
        var.dynamodb_table_arn,
        "${var.dynamodb_table_arn}/*"
      ]
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_dynamodb" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = aws_iam_policy.ecs_database_access.arn
}

resource "aws_security_group" "ecs_tasks" {
  name        = "${var.environment_name}-ecs-tasks-sg"
  description = "Security group for ECS Fargate tasks"
  vpc_id      = var.vpc_id

  egress {
    description = "Allow all outbound traffic (ECR, RDS, Redis, DynamoDB, internet)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name        = "${var.environment_name}-ecs-tasks-sg"
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

resource "aws_security_group_rule" "allow_alb_to_ecs" {
  count                    = var.alb_security_group_id != null ? 1 : 0
  type                     = "ingress"
  from_port                = 8080
  to_port                  = 8080
  protocol                 = "tcp"
  source_security_group_id = var.alb_security_group_id
  security_group_id        = aws_security_group.ecs_tasks.id
  description              = "Allow traffic from ALB to ECS tasks"
}

resource "aws_ecs_task_definition" "web_app" {
  family                   = "${var.environment_name}-${var.service_name}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution_role.arn
  task_role_arn            = aws_iam_role.ecs_task_role.arn

  container_definitions = jsonencode([
    {
      name      = var.service_name
      image     = coalesce(var.container_image, "public.ecr.aws/aws-containers/retail-store-sample-ui:latest")
      essential = true
      portMappings = [
        {
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
        }
      ]
      environment = [
        for k, v in var.environment_vars : {
          name  = k
          value = tostring(v)
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = var.service_name
        }
      }
      healthCheck = {
        command     = ["CMD-SHELL", "wget -q --spider http://localhost:8080${var.healthcheck_path} || exit 1"]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 15
      }
    }
  ])
}

resource "aws_ecs_service" "web_app" {
  name            = "${var.environment_name}-${var.service_name}"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.web_app.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false
  }

  dynamic "load_balancer" {
    for_each = var.target_group_arn != null ? [1] : []
    content {
      target_group_arn = var.target_group_arn
      container_name   = var.service_name
      container_port   = 8080
    }
  }
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "service_name" {
  value = aws_ecs_service.web_app.name
}

output "ecs_tasks_security_group_id" {
  value = aws_security_group.ecs_tasks.id
}

output "log_group_arn" {
  value = aws_cloudwatch_log_group.ecs.arn
}
