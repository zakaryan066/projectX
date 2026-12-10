# ECR Repositories Module - Creates container registries for eu-central-1
variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "repositories" {
  description = "Map of repository names and optional metadata"
  type = map(object({
    enabled = bool
    tags    = optional(map(string), {})
  }))
  default = {
    "retail-store-sample-ui" : { enabled = true }
    "retail-store-sample-catalog" : { enabled = true }
    "retail-store-sample-cart" : { enabled = true }
    "retail-store-sample-orders" : { enabled = true }
    "retail-store-sample-checkout" : { enabled = true }
  }
}

locals {
  enabled_repos = {
    for k, v in var.repositories : k => v
    if v.enabled
  }
}

resource "aws_ecr_repository" "this" {
  for_each             = local.enabled_repos
  name                 = each.key
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  tags = merge({
    Environment = var.environment_name
    ManagedBy   = "terraform"
    Application = "retail-store"
  }, each.value.tags)
}

output "ecr_repository_arns" {
  description = "Map of ECR repository ARNs"
  value       = { for k, v in aws_ecr_repository.this : k => v.arn }
}

output "ecr_repository_urls" {
  description = "Map of ECR repository URLs"
  value       = { for k, v in aws_ecr_repository.this : k => v.repository_url }
}
