variable "suffix" {}

resource "aws_secretsmanager_secret" "graph_api" {
  name                    = "delivery-platform/${var.suffix}/graph-api-credentials"
  description             = "Microsoft Graph API credentials (client_id, client_secret, tenant_id)"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "whatsapp" {
  name                    = "delivery-platform/${var.suffix}/whatsapp-credentials"
  description             = "WhatsApp Business API credentials (account_sid, auth_token)"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret" "payment_gateway" {
  name                    = "delivery-platform/${var.suffix}/payment-gateway-credentials"
  description             = "Payment gateway credentials (api_key, webhook_secret)"
  recovery_window_in_days = 7
}

output "notification_secret_arn" { value = aws_secretsmanager_secret.graph_api.arn }
output "whatsapp_secret_arn"     { value = aws_secretsmanager_secret.whatsapp.arn }
output "payment_secret_arn"      { value = aws_secretsmanager_secret.payment_gateway.arn }
