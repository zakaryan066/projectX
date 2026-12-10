# ECR Repositories Module - Creates containers registries for eu-central-1
variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "aws_account_id" {
  description = "AWS account ID for full ECR path (public.ecr.aws or ARN)"
  type        = string
  default     = null
}

resource "aws_ecr_repository" "this" {
  for_each             = toset(var.repositories)
  name                 = each.key
  image_tag_mutability = "MUTABLE"

  tags = merge({
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }, each.value.tags)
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

output "ecr_repository_arns" {
  description = "Map of ECR repository ARNs"
  value       = { for k, v in aws_ecr_repository.this : k => v.arn if v.enabled }
}
