# Capstone Terraform Outputs - Placeholder URLs (real URLs after ECS deployment)

output "application_url" {
  description = "UI service URL where the application can be accessed"
  value       = var.al_domain_name == "" ? "https://app.localhost" : "https://${var.al_domain_name}"
}

output "catalog_service_url" {
  description = "Catalog API endpoint (placeholder - will be defined after ECS deployment)"
  value       = "http://catalog-service:8080"
}

output "cart_service_url" {
  description = "Cart service endpoint (placeholder - will be defined after ECS deployment)"
  value       = "http://cart-service:8080"
}

output "orders_service_url" {
  description = "Orders service endpoint (placeholder - will be defined after ECS deployment)"
  value       = "http://orders-service:8080"
}

output "checkout_service_url" {
  description = "Checkout service endpoint (placeholder - will be defined after ECS deployment)"
  value       = "http://checkout-service:8080"
}
