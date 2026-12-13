module "vpc_networking" {
  source              = "./modules/vpc"
  aws_region          = var.aws_region
  environment_name    = var.environment_name
  vpc_cidr            = var.vpc_cidr
  public_subnet_cids  = var.public_subnet_cids
  private_subnet_cids = var.private_subnet_cids
}

module "alb" {
  domain_name       = local.domain_name
  source            = "./modules/alb"
  environment_name  = var.environment_name
  vpc_id            = module.vpc_networking.vpc_id
  public_subnet_ids = module.vpc_networking.public_subnet_ids
}

module "rds" {
  source              = "./modules/rds"
  environment_name    = var.environment_name
  vpc_id              = module.vpc_networking.vpc_id
  private_subnet_ids  = module.vpc_networking.private_subnet_ids
  catalog_db_name     = var.db_names.catalog
  orders_db_name      = var.db_names.orders
  master_username     = var.rds_master_username
  db_password         = random_password.db.result
  allowed_cidr_blocks = [var.vpc_cidr]
}

module "redis" {
  source              = "./modules/redis"
  environment_name    = var.environment_name
  vpc_id              = module.vpc_networking.vpc_id
  private_subnet_ids  = module.vpc_networking.private_subnet_ids
  allowed_cidr_blocks = [var.vpc_cidr]
}

module "dynamodb" {
  source           = "./modules/dynamodb"
  environment_name = var.environment_name
  table_name       = var.dynamodb_table_name
}

module "ecr" {
  source           = "./modules/ecr"
  environment_name = var.environment_name
  repositories     = var.ecr_repositories
}

module "ecs" {
  depends_on                 = [aws_lb_listener.https]
  source                     = "./modules/ecs"
  environment_name           = var.environment_name
  vpc_id                     = module.vpc_networking.vpc_id
  private_subnet_ids         = module.vpc_networking.private_subnet_ids
  container_insights_setting = var.container_insights_setting
  service_name               = var.service_name
  container_image            = var.container_image
  environment_vars = merge(var.environment_vars, {
    RETAIL_UI_ENDPOINTS_CATALOG  = "http://catalog.projectx.local:8080"
    RETAIL_UI_ENDPOINTS_CARTS    = "http://cart.projectx.local:8080"
    RETAIL_UI_ENDPOINTS_ORDERS   = "http://orders.projectx.local:8080"
    RETAIL_UI_ENDPOINTS_CHECKOUT = "http://checkout.projectx.local:8080"
  })
  healthcheck_path      = var.healthcheck_path
  desired_count         = var.desired_count
  target_group_arn      = module.alb.target_group_arn
  alb_security_group_id = module.alb.alb_security_group_id
  dynamodb_table_arn    = module.dynamodb.dynamodb_table_arn
}

output "cloudwatch_log_group" { value = module.ecs.log_group_arn }
output "aws_account_id" { value = data.aws_caller_identity.current.account_id }
output "alb_dns_name" { value = module.alb.alb_dns_name }

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
