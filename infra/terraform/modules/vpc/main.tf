# Simple VPC Module - No external dependencies

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR range"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cids" {
  description = "Public subnet CIDRs for AZ high availability"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cids" {
  description = "Private subnet CIDRs for private ECS tasks"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = merge({
    Name      = "${var.environment_name}-vpc"
    ManagedBy = "terraform"
  }, {})
}

resource "aws_subnet" "public1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cids[0]
  availability_zone       = "${var.environment_name}-a"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.environment_name}-public-subnet-a"
  }
}

resource "aws_subnet" "public2" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cids[1]
  availability_zone       = "${var.environment_name}-b"
  map_public_ip_on_launch = true

  tags = {
    Name = "${var.environment_name}-public-subnet-b"
  }
}

resource "aws_subnet" "private1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cids[0]
  availability_zone = "${var.environment_name}-a"

  tags = {
    Name = "${var.environment_name}-private-subnet-a"
  }
}

resource "aws_subnet" "private2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cids[1]
  availability_zone = "${var.environment_name}-b"

  tags = {
    Name = "${var.environment_name}-private-subnet-b"
  }
}

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Public subnet IDs for ALB/ECS deployment"
  value       = [aws_subnet.public1.id, aws_subnet.public2.id]
}

output "private_subnet_ids" {
  description = "Private subnet IDs for ECS Fargate tasks"
  value       = [aws_subnet.private1.id, aws_subnet.private2.id]
}
