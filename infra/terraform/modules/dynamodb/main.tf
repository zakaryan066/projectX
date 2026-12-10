# DynamoDB Module - Serverless database for Cart service
# No VPC dependencies, creates IAM role/policy for ECS task access

variable "environment_name" {
  description = "Environment identifier"
  type        = string
}

variable "table_name" {
  description = "DynamoDB table name for shopping carts"
  type        = string
  default     = "cart-items"
}

resource "aws_dynamodb_table" "carts" {
  name         = var.table_name
  billing_mode = "PAY_PER_REQUEST" # On-demand scaling

  hash_key = "cart_id"

  attribute {
    name = "cart_id"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "N"
  }

  attribute {
    name = "updated_at"
    type = "N"
  }

  # Global secondary index for TTL and queries
  global_secondary_index {
    partition_key        = "cart_id"
    projection_key       = ["created_at", "updated_at"]
    projection_type      = "ALL"
    read_capacity_units  = 1
    write_capacity_units = 1
    stream_view_type     = "NEW_AND_OLD_IMAGES"
    retain_stream_days   = 14
  }

  # TTL for cart items (expire after 30 days)
  time_to_live_enabled   = true
  time_to_live_attribute = "expires_at"

  point_in_time_recovery = true

  # Stream for real-time access to changes
  stream_specification {
    stream_view_type   = "NEW_AND_OLD_IMAGES"
    retain_stream_days = 14
  }

}

# IAM Role for DynamoDB access
resource "aws_iam_role" "dynamodb_access" {
  name = "${var.environment_name}-dynamodb-access"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = ["sts:AssumeRole"]
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })

}

# IAM Policy for DynamoDB access (least privilege)
resource "aws_iam_policy" "dynamodb_access" {
  name = "${var.environment_name}-dynamodb-access"
  policy = jsonencode({
    Statement = [
      {
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem",
          "dynamodb:Query",
          "dynamodb:BatchGetItem",
          "dynamodb:BatchWriteItem"
        ]
        Effect   = "Allow"
        Resource = "${aws_dynamodb_table.carts.arn}/*"
      }
    ]
  })
}

# Attach policy to role
resource "aws_iam_role_policy_attachment" "dynamodb_access_attach" {
  role       = aws_iam_role.dynamodb_access.name
  policy_arn = aws_iam_policy.dynamodb_access.arn

}

output "dynamodb_table_name" {
  description = "DynamoDB table name for carts"
  value       = aws_dynamodb_table.carts.name

}

output "dynamodb_table_arn" {
  description = "DynamoDB table ARN"
  value       = aws_dynamodb_table.carts.arn

}

output "dynamodb_access_role_arn" {
  description = "IAM role ARN for DynamoDB access"
  value       = aws_iam_role.dynamodb_access.arn

}

output "dynamodb_endpoint" {
  description = "DynamoDB endpoint (global)"
  value       = aws_dynamodb_table.carts.arn

}
