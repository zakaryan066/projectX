# DynamoDB Module - Carts table for eu-central-1

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "table_name" {
  description = "DynamoDB table name for carts"
  type        = string
  default     = "cart-items"
}

resource "aws_dynamodb_table" "carts" {
  name         = "${var.environment_name}-${var.table_name}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "cart_id"

  attribute {
    name = "cart_id"
    type = "S"
  }

  attribute {
    name = "updated_at"
    type = "S"
  }

  global_secondary_index {
    name            = "updated-at-index"
    hash_key        = "cart_id"
    range_key       = "updated_at"
    projection_type = "ALL"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = {
    Name        = "${var.environment_name}-${var.table_name}"
    Environment = var.environment_name
    ManagedBy   = "terraform"
    Application = "retail-store"
  }
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.carts.name
}

output "dynamodb_table_arn" {
  value = aws_dynamodb_table.carts.arn
}
