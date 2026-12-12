variable "environment_name" {
  type = string
}

variable "table_name" {
  type    = string
  default = "cart-items"
}

# Схема соответствует сервису cart (DynamoItemEntity):
# ключ раздела "id" и глобальный индекс по "customerId".
resource "aws_dynamodb_table" "carts" {
  name         = "${var.environment_name}-${var.table_name}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  global_secondary_index {
    name            = "idx_global_customerId"
    hash_key        = "customerId"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = {
    Name        = "${var.environment_name}-${var.table_name}"
    Environment = var.environment_name
    ManagedBy   = "terraform"
  }
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.carts.name
}

output "dynamodb_table_arn" {
  value = aws_dynamodb_table.carts.arn
}
