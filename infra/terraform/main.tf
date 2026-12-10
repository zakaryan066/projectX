module "vpc_networking" {
  source              = "./modules/vpc"
  environment_name    = var.environment_name
  vpc_cidr            = var.vpc_cidr
  public_subnet_cids  = var.public_subnet_cids
  private_subnet_cids = var.private_subnet_cids
}

module "alb" {
  source            = "./modules/alb"
  environment_name  = var.environment_name
  vpc_id            = module.vpc_networking.vpc_id
  public_subnet_ids = module.vpc_networking.public_subnet_ids
}

module "rds" {
  source             = "./modules/rds"
  environment_name   = var.environment_name
  vpc_id             = module.vpc_networking.vpc_id
  private_subnet_ids = module.vpc_networking.private_subnet_ids
  catalog_db_name    = var.db_names.catalog
  orders_db_name     = var.db_names.orders
  master_username    = var.rds_master_username
  db_password        = var.db_password
}

module "redis" {
  source             = "./modules/redis"
  environment_name   = var.environment_name
  vpc_id             = module.vpc_networking.vpc_id
  private_subnet_ids = module.vpc_networking.private_subnet_ids
}

module "dynamodb" {
  source           = "./modules/dynamodb"
  environment_name = var.environment_name
  table_name       = var.dynamodb_table_name
}

module "ecr" {
  source           = "./modules/ecr"
  environment_name = var.environment_name
}

module "ecs" {
  source             = "./modules/ecs"
  environment_name   = var.environment_name
  vpc_id             = module.vpc_networking.vpc_id
  private_subnet_ids = module.vpc_networking.private_subnet_ids
}

output "cloudwatch_log_group" {
  description = "ECS tasks CloudWatch log group"
  value       = module.ecs.log_group_arn
}

output "aws_account_id" {
  description = "AWS account ID for ECR repository paths"
  value       = data.aws_caller_identity.current.account_id
}

data "aws_region" "current" {}

data "aws_caller_identity" "current" {}
