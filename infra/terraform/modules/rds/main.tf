# RDS PostgreSQL Module - Catalog & Orders databases in private subnets

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for RDS subnet group"
  type        = list(string)
}

variable "catalog_db_name" {
  description = "Catalog database name"
  type        = string
  default     = "catalogdb"
}

variable "orders_db_name" {
  description = "Orders database name"
  type        = string
  default     = "ordersdb"
}

variable "master_username" {
  description = "Master DB username"
  type        = string
  default     = "capstone_admin"
}

variable "db_password" {
  description = "Master DB password"
  type        = string
  sensitive   = true
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to connect to PostgreSQL"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

resource "aws_db_subnet_group" "rds" {
  name       = "${var.environment_name}-rds-subnet-group"
  subnet_ids = var.private_subnet_ids

  tags = {
    Name      = "${var.environment_name}-rds-subnet-group"
    ManagedBy = "terraform"
  }
}

resource "aws_security_group" "rds_access" {
  name        = "${var.environment_name}-rds-sg"
  description = "Allow PostgreSQL access from private VPC subnets"
  vpc_id      = var.vpc_id

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name      = "${var.environment_name}-rds-sg"
    ManagedBy = "terraform"
  }
}

resource "aws_security_group_rule" "allow_postgres" {
  type              = "ingress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.rds_access.id
  description       = "Allow PostgreSQL from VPC CIDR"
}

resource "aws_db_instance" "catalog_db" {
  identifier             = "${var.environment_name}-catalog-db"
  engine                 = "postgres"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp3"
  db_name                = var.catalog_db_name
  username               = var.master_username
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds_access.id]
  skip_final_snapshot    = true
  publicly_accessible    = false

  tags = {
    Name        = "${var.environment_name}-catalog-db"
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

resource "aws_db_instance" "orders_db" {
  identifier             = "${var.environment_name}-orders-db"
  engine                 = "postgres"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp3"
  db_name                = var.orders_db_name
  username               = var.master_username
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds_access.id]
  skip_final_snapshot    = true
  publicly_accessible    = false

  tags = {
    Name        = "${var.environment_name}-orders-db"
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

output "catalog_db_endpoint" {
  value = aws_db_instance.catalog_db.address
}

output "orders_db_endpoint" {
  value = aws_db_instance.orders_db.address
}

output "rds_port" {
  value = 5432
}

output "rds_security_group_id" {
  value = aws_security_group.rds_access.id
}
