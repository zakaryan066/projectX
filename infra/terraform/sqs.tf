resource "aws_sqs_queue" "orders" {
  name                    = "${var.environment_name}-orders-events"
  sqs_managed_sse_enabled = true
}

resource "aws_iam_role" "orders_task" {
  name = "${var.environment_name}-ecs-orders-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "orders_sqs" {
  name = "${var.environment_name}-ecs-orders-sqs"
  role = aws_iam_role.orders_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sqs:SendMessage", "sqs:GetQueueUrl", "sqs:GetQueueAttributes"]
      Resource = aws_sqs_queue.orders.arn
    }]
  })
}
