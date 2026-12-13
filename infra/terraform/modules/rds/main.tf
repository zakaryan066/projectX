variable "environment_name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "catalog_db_name" {
  type    = string
  default = "catalogdb"
}

variable "orders_db_name" {
  type    = string
  default = "ordersdb"
}

variable "master_username" {
  type    = string
  default = "capstone_admin"
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "allowed_cidr_blocks" {
  type    = list(string)
  default = ["10.0.0.0/16"]
}

resource "aws_db_subnet_group" "rds" {
  name       = "${var.environment_name}-rds-subnet-group"
  subnet_ids = var.private_subnet_ids
}

resource "aws_security_group" "rds_access" {
  name        = "${var.environment_name}-rds-sg"
  description = "Allow PostgreSQL access from VPC"
  vpc_id      = var.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group_rule" "allow_postgres" {
  type              = "ingress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.rds_access.id
  description       = "Allow PostgreSQL from VPC"
}

resource "aws_security_group_rule" "allow_mysql" {
  type              = "ingress"
  from_port         = 3306
  to_port           = 3306
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.rds_access.id
  description       = "Allow MySQL from VPC (catalog)"
}

resource "aws_db_instance" "catalog_db" {
  identifier             = "${var.environment_name}-catalog-db"
  engine                 = "mysql"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp3"
  db_name                = var.catalog_db_name
  username               = var.master_username
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds_access.id]
  skip_final_snapshot    = true
  apply_immediately      = true
  publicly_accessible    = false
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
  apply_immediately      = true
  publicly_accessible    = false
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

output "catalog_db_port" {
  value = 3306
}
