# Individual ECS Service Module
# Creates ECS cluster, task definition, and service

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for ECS tasks"
  type        = list(string)
}

variable "service_name" {
  description = "Name of the ECS service"
  type        = string
}

variable "container_image" {
  description = "Container image URI (including repository and tag)"
  type        = string
}

variable "healthcheck_path" {
  description = "HTTP path for health checks"
  type        = string
  default     = "/health"
}

locals {
  ecs_cluster_name = "${var.environment_name}-ecs-cluster"

  task_definition_family = "${var.environment_name}-${var.service_name}"

  # Container definition with security best practices
  container_definition = jsonencode([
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

      # Security: Non-root user (simulated via image)
      readonlyRootFilesystem = false

      environment = [
        {
          name  = "PORT"
          value = "8080"
        },
        {
          name  = "SPRING_PROFILES_ACTIVE"
          value = "prod"
        },
        {
          name  = "RETAIL_UI_DISABLE_DEMO_WARNINGS"
          value = "true"
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = "/ecs/${var.environment_name}"
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = var.service_name
        }
      }

      healthCheck = {
        command     = ["CMD", "wget", "-q", "--spider", "-O-", "${healthcheck_path}"]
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

      environment = [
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
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = "/ecs/${var.environment_name}"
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

data "aws_region" "current" {}
