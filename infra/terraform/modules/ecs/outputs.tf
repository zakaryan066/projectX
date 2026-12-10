# Outputs for all ECS services
output "ui_service_url" {
  description = "UI service URL"
  value       = "${var.environment_name}-ui-service.localhost"
}

output "catalog_service_url" {
  description = "Catalog service URL"
  value       = "${var.environment_name}-catalog-service.localhost"
}

output "cart_service_url" {
  description = "Cart service URL"
  value       = "${var.environment_name}-cart-service.localhost"
}

output "orders_service_url" {
  description = "Orders service URL"
  value       = "${var.environment_name}-orders-service.localhost"
}

output "checkout_service_url" {
  description = "Checkout service URL"
  value       = "${var.environment_name}-checkout-service.localhost"
}
