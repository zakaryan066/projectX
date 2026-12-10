# Capstone Terraform Variables - Complete wiring for eu-central-1 ECS Infrastructure

variable "aws_region" {
  description = "AWS Region for deployment (Frankfurt)"
  type        = string
  default     = "eu-central-1"
}

variable "environment_name" {
  description = "Environment name (e.g., retail-store-ecs-capstone)"
  type        = string
  default     = "retail-store-ecs-capstone"
}

variable "enable_opentelemetry" {
  description = "Enable OpenTelemetry tracing"
  type        = bool
  default     = false
}

variable "container_insights_setting" {
  description = "ECS Container Insights setting (enhanced or disabled)"
  type        = string
  default     = "disabled"
  validation {
    condition     = contains(["enhanced", "disabled"], var.container_insights_setting)
    error_message = "container_insights_setting must be either 'enhanced' or 'disabled'"
  }
}

variable "db_names" {
  description = "Database names for RDS"
  type = object({
    catalog = string
    orders  = string
  })
  default = {
    catalog = "catalogdb"
    orders  = "ordersdb"
  }
}

variable "dynamodb_table_name" {
  description = "DynamoDB table name for shopping carts"
  type        = string
  default     = "cart-items"
}

variable "db_password" {
  description = "Master password for RDS databases (use secrets manager in production)"
  type        = string
  sensitive   = true
  default     = "test-password-please-change-on-deploy"
}

variable "rds_master_username" {
  description = "RDS master username (can use Secrets Manager in production)"
  type        = string
  default     = "capstone_admin"
}

variable "vpc_cidr" {
  description = "VPC CIDR range"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cids" {
  description = "Public subnet CIDRs for AZ high availability (for ALB)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cids" {
  description = "Private subnet CIDRs for private ECS tasks (for RDS, Redis, Fargate)"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

variable "container_images" {
  description = "Override image tags per service (dev/prod)"
  type = object({
    ui       = optional(string, "latest")
    catalog  = optional(string, "latest")
    cart     = optional(string, "latest")
    checkout = optional(string, "latest")
    orders   = optional(string, "latest")
  })
  default = {}
}

variable "al_domain_name" {
  description = "Optional domain name to point ALB to (for Route53 setup later)"
  type        = string
  default     = ""
}

variable "ecr_repositories" {
  description = "ECR repositories to create in eu-central-1"
  type = map(object({
    enabled = bool
    tags    = optional(map(string), {})
  }))
  default = {
    "retail-store-sample-ui" : { enabled = true }
    "retail-store-sample-catalog" : { enabled = true }
    "retail-store-sample-cart" : { enabled = true }
    "retail-store-sample-orders" : { enabled = true }
    "retail-store-sample-checkout" : { enabled = true }
  }
}

variable "desired_count" {
  description = "Desired ECS service replicas"
  type        = number
  default     = 2
}

variable "service_name" {
  description = "ECS task/service name (used for single UI app)"
  type        = string
  default     = "ui-service"
}

variable "healthcheck_path" {
  description = "HTTP path for health checks"
  type        = string
  default     = "/"
}

variable "container_image" {
  description = "Container image URI (including repository and tag)"
  type        = string
  default     = null
}

variable "environment_vars" {
  description = "JSON object of environment variables for containers"
  type        = any
  default     = {}
}
