# RDS Databases Module - MySQL for Catalog, PostgreSQL for Orders
# Receives VPC info, creates security groups that allow access from ECS task SG

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID to deploy databases in"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for RDS database deployment (multi-AZ)"
  type        = list(string)
}

variable "catalog_db_name" {
  description = "MySQL database name for catalog service"
  type        = string
}

variable "orders_db_name" {
  description = "PostgreSQL database name for orders service"
  type        = string
}

variable "master_username" {
  description = "Master username for RDS databases"
  type        = string
}

variable "db_password" {
  description = "Master password (passed securely from caller, use Secrets Manager in prod)"
  type        = string
  sensitive   = true
}

# Create ECS task security group that can connect to all databases
resource "aws_security_group" "ecs_task_db_access" {
  name        = "${var.environment_name}-ecs-tasks-database-access"
  description = "Security group for ECS tasks - allows access to RDS and ElastiCache"
  vpc_id      = var.vpc_id

}

resource "aws_security_group_rule" "allow_catalog_db" {
  type              = "ingress"
  from_port         = 3306
  to_port           = 3306
  protocol          = "tcp"
  security_group_id = aws_security_group.ecs_task_db_access.id
}

resource "aws_security_group_rule" "allow_orders_db" {
  type              = "ingress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  security_group_id = aws_security_group.ecs_task_db_access.id
}

resource "aws_security_group_rule" "allow_redis_cache" {
  type              = "ingress"
  from_port         = 6379
  to_port           = 6379
  protocol          = "tcp"
  security_group_id = aws_security_group.ecs_task_db_access.id
}

resource "aws_security_group_rule" "allow_dynamodb" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  security_group_id = aws_security_group.ecs_task_db_access.id
}

# MySQL Database for Catalog Service (Multi-AZ for HA)
resource "aws_db_instance" "catalog_db" {
  identifier     = "${var.environment_name}-catalog-db"
  engine         = "mysql"
  engine_version = "8.0"
  db_name        = var.catalog_db_name

  instance_class    = "db.t3.micro"
  allocated_storage = 20
  multi_az          = true

  username       = var.master_username
  password       = var.db_password
  skip_checksums = true

  storage_encrypted = true

  vpc_security_group_ids = [aws_security_group.ecs_task_db_access.id]
  db_subnet_group_name   = aws_db_subnet_group.rds.name

  publicly_accessible = false

  storage_type = "gp3"
}

# PostgreSQL Database for Orders Service (Multi-AZ for HA)
resource "aws_db_instance" "orders_db" {
  identifier     = "${var.environment_name}-orders-db"
  engine         = "postgres"
  engine_version = "15"

  instance_class    = "db.t3.micro"
  allocated_storage = 20
  multi_az          = true

  username = var.master_username
  password = var.db_password

  storage_encrypted = true

  vpc_security_group_ids = [aws_security_group.ecs_task_db_access.id]
  db_subnet_group_name   = aws_db_subnet_group.rds.name

  publicly_accessible = false

  storage_type = "gp3"
}

# DB Subnet Group for RDS (uses private subnets from VPC)
resource "aws_db_subnet_group" "rds" {
  name        = "${var.environment_name}-rds-db-subnet-group"
  description = "RDS subnet group for databases in private subnets"

  subnet_ids = var.private_subnet_ids

  tags = merge({
    Name      = var.environment_name
    ManagedBy = "terraform"
  }, {})
}

# Security groups for individual DBs (deprecated, using shared SG now)
resource "aws_security_group" "catalog_db_old" {
  name        = "${var.environment_name}-catalog-db-sg"
  description = "Security group for catalog database (shared with ECS tasks)"
  vpc_id      = var.vpc_id

}

resource "aws_security_group" "orders_db_old" {
  name        = "${var.environment_name}-orders-db-sg"
  description = "Security group for orders database (shared with ECS tasks)"
  vpc_id      = var.vpc_id

}

output "catalog_db_endpoint" {
  description = "MySQL endpoint for catalog service"
  value       = aws_db_instance.catalog_db.endpoint[0].address
}

output "catalog_db_port" {
  description = "MySQL port"
  value       = "3306"
}

output "catalog_db_name" {
  description = "MySQL database name"
  value       = var.catalog_db_name
}

output "orders_db_endpoint" {
  description = "PostgreSQL endpoint for orders service"
  value       = aws_db_instance.orders_db.endpoint[0].address
}

output "orders_db_port" {
  description = "PostgreSQL port"
  value       = "5432"
}

output "orders_db_name" {
  description = "PostgreSQL database name"
  value       = var.orders_db_name
}
