variable "suffix" {}
variable "lambda_arns" { type = map(string) }
variable "sqs_dlq_arn" {}
variable "log_retention_days" {}
variable "alarm_email" {}

resource "aws_sns_topic" "alarms" {
  name = "delivery-platform-alarms-${var.suffix}"
}

resource "aws_sns_topic_subscription" "alarm_email" {
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

# Alarm: notification DLQ has messages (failed notifications)
resource "aws_cloudwatch_metric_alarm" "dlq_messages" {
  alarm_name          = "delivery-platform-notification-dlq-${var.suffix}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Messages in notification DLQ — failed notifications require investigation"
  alarm_actions       = [aws_sns_topic.alarms.arn]

  dimensions = {
    QueueName = "delivery-platform-notification-dlq-${var.suffix}"
  }
}

# Alarm: Lambda errors across all functions
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  for_each = var.lambda_arns

  alarm_name          = "delivery-platform-${each.key}-errors-${var.suffix}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 60
  statistic           = "Sum"
  threshold           = 5
  alarm_description   = "Lambda function ${each.key} error rate exceeded threshold"
  alarm_actions       = [aws_sns_topic.alarms.arn]

  dimensions = {
    FunctionName = "delivery-platform-${each.key}-${var.suffix}"
  }
}

output "alarm_topic_arn" { value = aws_sns_topic.alarms.arn }
