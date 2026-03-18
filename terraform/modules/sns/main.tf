variable "suffix" {}

# SMS topic for order dispatch alerts to drivers
resource "aws_sns_topic" "sms_notifications" {
  name = "delivery-platform-sms-${var.suffix}"
}

output "sms_topic_arn" { value = aws_sns_topic.sms_notifications.arn }
