locals {
  extra_services = {
    catalog = {
      image            = "${module.ecr.ecr_repository_urls["retail-store-sample-catalog"]}:${var.container_images.catalog}"
      healthcheck_path = "/health"
      env = {
        GIN_MODE                            = "release"
        RETAIL_CATALOG_PERSISTENCE_PROVIDER = "mysql"
        RETAIL_CATALOG_PERSISTENCE_USER     = var.rds_master_username
        RETAIL_CATALOG_PERSISTENCE_ENDPOINT = "${module.rds.catalog_db_endpoint}:${module.rds.catalog_db_port}"
        RETAIL_CATALOG_PERSISTENCE_DB_NAME  = var.db_names.catalog
        RETAIL_CATALOG_PERSISTENCE_PASSWORD = random_password.db.result
        RETAIL_CATALOG_SEARCH_ENABLED       = "false"
      }
    }
    cart = {
      image            = "${module.ecr.ecr_repository_urls["retail-store-sample-cart"]}:${var.container_images.cart}"
      healthcheck_path = "/actuator/health"
      env = {
        SERVER_TOMCAT_ACCESSLOG_ENABLED               = "true"
        RETAIL_CART_PERSISTENCE_PROVIDER              = "dynamodb"
        RETAIL_CART_PERSISTENCE_DYNAMODB_TABLE_NAME   = module.dynamodb.dynamodb_table_name
        RETAIL_CART_PERSISTENCE_DYNAMODB_CREATE_TABLE = "false"
        AWS_REGION                                    = var.aws_region
      }
    }
    checkout = {
      image            = "${module.ecr.ecr_repository_urls["retail-store-sample-checkout"]}:${var.container_images.checkout}"
      healthcheck_path = "/health"
      env = {
        RETAIL_CHECKOUT_PERSISTENCE_PROVIDER  = "redis"
        RETAIL_CHECKOUT_ENDPOINTS_ORDERS      = "http://orders.projectx.local:8080"
        RETAIL_CHECKOUT_PERSISTENCE_REDIS_URL = "redis://${module.redis.redis_endpoint}:${module.redis.redis_port}"
      }
    }
    orders = {
      image            = "${module.ecr.ecr_repository_urls["retail-store-sample-orders"]}:${var.container_images.orders}"
      healthcheck_path = "/actuator/health"
      env = {
        SERVER_TOMCAT_ACCESSLOG_ENABLED    = "true"
        RETAIL_ORDERS_PERSISTENCE_PROVIDER = "postgres"
        RETAIL_ORDERS_MESSAGING_PROVIDER   = "sqs"
        RETAIL_ORDERS_MESSAGING_SQS_TOPIC  = aws_sqs_queue.orders.name
        AWS_REGION                         = var.aws_region
        RETAIL_ORDERS_PERSISTENCE_ENDPOINT = "${module.rds.orders_db_endpoint}:${module.rds.rds_port}"
        RETAIL_ORDERS_PERSISTENCE_NAME     = var.db_names.orders
        RETAIL_ORDERS_PERSISTENCE_USERNAME = var.rds_master_username
        RETAIL_ORDERS_PERSISTENCE_PASSWORD = random_password.db.result
      }
    }
  }
}

resource "aws_ecs_task_definition" "extra" {
  for_each                 = local.extra_services
  family                   = "projectx-${each.key}-service"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/projectx-ecs-exec-role"
  task_role_arn            = each.key == "orders" ? aws_iam_role.orders_task.arn : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/projectx-ecs-task-role"

  container_definitions = jsonencode([
    {
      name      = "${each.key}-service"
      image     = each.value.image
      essential = true
      portMappings = [
        {
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
        }
      ]
      environment = [
        for k, v in each.value.env : {
          name  = k
          value = tostring(v)
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = "/ecs/projectx"
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = each.key
        }
      }
      healthCheck = {
        command     = ["CMD-SHELL", "curl -fs -o /dev/null http://localhost:8080${each.value.healthcheck_path} || exit 1"]
        interval    = 30
        timeout     = 10
        retries     = 5
        startPeriod = 120
      }
    }
  ])
}

resource "aws_ecs_service" "extra" {
  for_each        = local.extra_services
  name            = "projectx-${each.key}-service"
  cluster         = "arn:aws:ecs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:cluster/projectx-cluster"
  task_definition = aws_ecs_task_definition.extra[each.key].arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  service_registries {
    registry_arn = aws_service_discovery_service.svc[each.key].arn
  }

  network_configuration {
    subnets          = module.vpc_networking.private_subnet_ids
    security_groups  = [module.ecs.ecs_tasks_security_group_id]
    assign_public_ip = false
  }
}
