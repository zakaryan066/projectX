resource "aws_service_discovery_private_dns_namespace" "main" {
  name = "projectx.local"
  vpc  = module.vpc_networking.vpc_id
}

resource "aws_service_discovery_service" "svc" {
  for_each = local.extra_services
  name     = each.key

  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.main.id
    routing_policy = "MULTIVALUE"
    dns_records {
      type = "A"
      ttl  = 10
    }
  }

  health_check_custom_config {
    failure_threshold = 1
  }
}

# Разрешаем задачам ходить друг к другу по порту 8080
resource "aws_security_group_rule" "tasks_to_tasks" {
  type                     = "ingress"
  from_port                = 8080
  to_port                  = 8080
  protocol                 = "tcp"
  security_group_id        = module.ecs.ecs_tasks_security_group_id
  source_security_group_id = module.ecs.ecs_tasks_security_group_id
  description              = "Service-to-service traffic inside ECS tasks"
}
