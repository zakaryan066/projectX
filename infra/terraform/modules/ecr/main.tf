variable "environment_name" {
  type = string
}

variable "repositories" {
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
  }, each.value.tags)
}

output "ecr_repository_arns" {
  value = { for k, v in aws_ecr_repository.this : k => v.arn }
}

output "ecr_repository_urls" {
  value = { for k, v in aws_ecr_repository.this : k => v.repository_url }
}
