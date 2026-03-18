variable "suffix" {}

resource "aws_sqs_queue" "notification_dlq" {
  name                      = "delivery-platform-notification-dlq-${var.suffix}"
  message_retention_seconds = 1209600 # 14 days
}

resource "aws_sqs_queue" "notification" {
  name                       = "delivery-platform-notification-${var.suffix}"
  visibility_timeout_seconds = 60
  message_retention_seconds  = 86400 # 1 day

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.notification_dlq.arn
    maxReceiveCount     = 3
  })
}

output "notification_queue_url" { value = aws_sqs_queue.notification.url }
output "notification_queue_arn" { value = aws_sqs_queue.notification.arn }
output "dlq_url"                { value = aws_sqs_queue.notification_dlq.url }
output "dlq_arn"                { value = aws_sqs_queue.notification_dlq.arn }
