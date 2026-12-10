# ElastiCache Redis Module - For Checkout Service
# Receives VPC info and private subnets, creates security group for task access

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for Redis deployment"
  type        = list(string)
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to access Redis (defaults to VPC CIDR)"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

resource "aws_security_group" "redis_access" {
  name        = "${var.environment_name}-redis-access-sg"
  description = "Security group for ECS tasks and ElastiCache Redis access"
  vpc_id      = var.vpc_id

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group_rule" "allow_redis" {
  type              = "ingress"
  from_port         = 6379
  to_port           = 6379
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.redis_access.id
  description       = "Allow Redis port 6379 from allowed CIDRs"
}

resource "aws_elasticache_subnet_group" "redis" {
  name        = "${var.environment_name}-redis-subnet-group"
  description = "Subnet group for ElastiCache Redis cluster in private subnets"
  subnet_ids  = var.private_subnet_ids
}

resource "aws_elasticache_cluster" "redis" {
  cluster_id           = "${var.environment_name}-redis-cache"
  engine               = "redis"
  node_type            = "cache.t3.micro"
  num_cache_nodes      = 1
  apply_immediately    = true
  security_group_ids   = [aws_security_group.redis_access.id]
  subnet_group_name    = aws_elasticache_subnet_group.redis.name
}

output "redis_endpoint" {
  description = "Redis primary endpoint"
  value       = aws_elasticache_cluster.redis.cache_nodes[0].address
}

output "redis_port" {
  description = "Redis port"
  value       = "6379"
}

output "redis_security_group_id" {
  description = "Redis security group ID"
  value       = aws_security_group.redis_access.id
}
