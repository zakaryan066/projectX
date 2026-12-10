# ECS Module - Cluster, Task Definitions, Services with IAM Roles
# Creates complete ECS infrastructure in private subnets

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for ECS cluster deployment"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for ECS Fargate tasks (2+ subnets for HA)"
  type        = list(string)
}

# CloudWatch Log Group for all ECS tasks
resource "aws_cloudwatch_log_group" "ecs_tasks" {
  name              = "/ecs/${var.environment_name}/tasks"
  retention_in_days = 30

}

# ECS Cluster - Fargate only (no EC2)
resource "aws_ecs_cluster" "main" {
  name = "${var.environment_name}-ecs-cluster"

  setting {
    name  = "containerInsights"
    value = var.container_insights_setting
  }

  capacity_providers = ["FARGATE"]
  default_capacity_provider_strategy {
    weight             = 1
    capacity_providers = ["FARGATE"]
  }

  tags = merge({
    Name      = var.environment_name
    ManagedBy = "terraform"
  }, {})
}

# IAM Role for ECS Tasks - Least Privilege for all services
resource "aws_iam_role" "ecs_task_role" {
  name = "${var.environment_name}-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = ["sts:AssumeRole"]
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

}

# Attach IAM policies to ECS task role (least privilege)
resource "aws_iam_role_policy_attachment" "ecs_task_ssm" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceRole"
}

resource "aws_iam_role_policy_attachment" "ecs_task_ecr_read" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "ecs_task_logs" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchLogsFullAccess"
}

# Additional custom policy for RDS/Redis/DynamoDB access
resource "aws_iam_policy" "ecs_database_access" {
  name = "${var.environment_name}-database-access"
  policy = jsonencode({
    Statement = [
      {
        Action   = ["rds-db:connect"]
        Effect   = "Allow"
        Resource = "*"
      },
      {
        Action   = ["elasticache:*"]
        Effect   = "Allow"
        Resource = "*"
      },
      {
        Action   = ["dynamodb:GetItem", "dynamodb:Query", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem"]
        Effect   = "Allow"
        Resource = "${module.dynamodb.dynamodb_table_arn}/*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_database_access_attach" {
  role       = aws_iam_role.ecs_task_role.name
  policy_arn = aws_iam_policy.ecs_database_access.arn

}

# ECS Task Definition for multi-container apps (UI + CloudWatch agent)
resource "aws_ecs_task_definition" "web_app" {
  family                   = "${var.environment_name}-web-app-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_task_role.arn
  task_role_arn            = aws_iam_role.ecs_task_role.arn

  container_definitions = jsonencode([
    {
      name      = var.service_name
      image     = var.container_image
      essential = true

      portMappings = [
        {
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
          name          = "${var.service_name}-http"
        }
      ]

      environment = jsondecode(var.environment_vars)

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_tasks.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = var.service_name
        }
      }

      healthCheck = {
        command     = ["CMD", "wget", "-q", "--spider", "-O-", "${var.healthcheck_path}"]
        interval    = 10
        timeout     = 5
        retries     = 3
        startPeriod = 60
      }

      # Resource limits for Fargate
      cpu    = "256"
      memory = "512"
    },
    {
      name      = "cloudwatch-agent"
      essential = true

      environment = jsonencode([
        {
          name = "CW_CONFIG_CONTENT"
          value = jsonencode({
            agent = {}
            traces = {
              traces_collected = {
                otlp = {}
              }
            }
          })
        }
      ])

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_tasks.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = "cloudwatch-agent"
        }
      }

      portMappings = [
        {
          containerPort = 4318
          protocol      = "tcp"
        }
      ]
    }
  ])
}

# ECS Service - Deploy task definition to cluster
resource "aws_ecs_service" "web_app" {
  name            = "${var.environment_name}-${var.service_name}-service"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.web_app.arn
  desired_count   = var.desired_count

  launch_type = "FARGATE"

  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = false # Private-only for Fargate
  }

  # Health check for service
  health_check_grace_period_seconds = 60
  health_check_interval_seconds     = 30
  health_check_timeout_seconds      = 5
  healthy_threshold                 = 2
  unhealthy_threshold               = 2

}

resource "aws_security_group" "ecs_tasks" {
  name        = "${var.environment_name}-ecs-tasks-sg"
  description = "Security group for ECS Fargate tasks - allows outbound access only"
  vpc_id      = var.vpc_id

}

# Allow outbound traffic to AWS services (RDS, Redis, DynamoDB)
resource "aws_security_group_rule" "allow_db_outbound" {
  type              = "egress"
  from_port         = 0
  to_port           = 65535
  protocol          = "tcp"
  security_group_id = aws_security_group.ecs_tasks.id
}

data "aws_region" "current" {}