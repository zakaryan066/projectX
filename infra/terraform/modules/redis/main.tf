# Elasticache Redis Module - For Checkout Service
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

# Create security group that ECS tasks can use to connect to Redis
resource "aws_security_group" "redis_access" {
  name        = "${var.environment_name}-redis-access-sg"
  description = "Security group for ECS tasks - allows access to Redis cache"
  vpc_id      = var.vpc_id

}

# Security group rule: allow Redis from ECS task SG
resource "aws_security_group_rule" "allow_redis" {
  type              = "ingress"
  from_port         = 6379
  to_port           = 6379
  protocol          = "tcp"
  security_group_id = aws_security_group.redis_access.id
}

resource "aws_elasticache_cluster" "redis" {
  cluster_id = "${var.environment_name}-redis-cache"
  engine     = "redis"
  node_type  = "cache.t3.micro"

  num_cache_nodes = 1

  # Multi-AZ for high availability (fails over automatically)
  apply_immediately = true

  vpc_security_group_ids = [aws_security_group.redis_access.id]

  az_mode = "multi-az"

  subnet_group_name = aws_elasticache_subnet_group.redis.name

}

resource "aws_elasticache_subnet_group" "redis" {
  name        = "${var.environment_name}-redis-subnet-group"
  description = "Subnet group for ElastiCache Redis cluster in private subnets"

  subnet_ids = var.private_subnet_ids

}

output "redis_endpoint" {
  description = "Redis primary endpoint (password-protected via env var)"
  value       = aws_elasticache_cluster.redis.cache_nodes[0].address

}

output "redis_port" {
  description = "Redis port"
  value       = "6379"

}
