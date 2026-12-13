output "application_url" {
  description = "Store URL"
  value       = "http://${module.alb.alb_dns_name}"
}
