variable "suffix" {}
variable "lambda_arns" { type = map(string) }
variable "notification_queue" {}

resource "aws_cloudwatch_event_bus" "main" {
  name = "delivery-platform-bus-${var.suffix}"
}

# order.created → dispatch-handler
resource "aws_cloudwatch_event_rule" "order_created" {
  name           = "order-created-${var.suffix}"
  event_bus_name = aws_cloudwatch_event_bus.main.name

  event_pattern = jsonencode({
    source      = ["delivery-platform"]
    detail-type = ["order.created"]
  })
}

resource "aws_cloudwatch_event_target" "dispatch" {
  rule           = aws_cloudwatch_event_rule.order_created.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "dispatch-handler"
  arn            = var.lambda_arns["dispatch-handler"]
}

# order.in_transit → notification-handler (via SQS)
resource "aws_cloudwatch_event_rule" "order_in_transit" {
  name           = "order-in-transit-${var.suffix}"
  event_bus_name = aws_cloudwatch_event_bus.main.name

  event_pattern = jsonencode({
    source      = ["delivery-platform"]
    detail-type = ["order.in_transit"]
  })
}

resource "aws_cloudwatch_event_target" "notification_queue" {
  rule           = aws_cloudwatch_event_rule.order_in_transit.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "notification-queue"
  arn            = var.notification_queue
}

# order.delivered → wallet-handler
resource "aws_cloudwatch_event_rule" "order_delivered" {
  name           = "order-delivered-${var.suffix}"
  event_bus_name = aws_cloudwatch_event_bus.main.name

  event_pattern = jsonencode({
    source      = ["delivery-platform"]
    detail-type = ["order.delivered"]
  })
}

resource "aws_cloudwatch_event_target" "wallet" {
  rule           = aws_cloudwatch_event_rule.order_delivered.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "wallet-handler"
  arn            = var.lambda_arns["wallet-handler"]
}

# All domain events → audit-writer
resource "aws_cloudwatch_event_rule" "all_events" {
  name           = "all-domain-events-${var.suffix}"
  event_bus_name = aws_cloudwatch_event_bus.main.name

  event_pattern = jsonencode({
    source = ["delivery-platform"]
  })
}

resource "aws_cloudwatch_event_target" "audit" {
  rule           = aws_cloudwatch_event_rule.all_events.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "audit-writer"
  arn            = var.lambda_arns["audit-writer"]
}

output "bus_name" { value = aws_cloudwatch_event_bus.main.name }
output "bus_arn"  { value = aws_cloudwatch_event_bus.main.arn }
