# ── Variables ─────────────────────────────────────────────────────────────────

variable "suffix" {
  description = "Workspace suffix appended to all resource names."
}

variable "aws_region" {
  description = "AWS region."
}

variable "memory_size" {
  description = "Lambda memory size in MB."
  type        = number
}

variable "log_retention_days" {
  description = "CloudWatch log group retention in days."
  type        = number
}

variable "iam_roles" {
  description = "Map of function name to IAM role ARN."
  type        = map(string)
}

variable "main_table_name" {
  description = "DynamoDB main table name."
}

variable "audit_table_name" {
  description = "DynamoDB audit table name."
}

variable "documents_bucket" {
  description = "S3 documents bucket name."
}

variable "reports_bucket" {
  description = "S3 reports bucket name."
}

variable "event_bus_name" {
  description = "EventBridge custom bus name."
}

variable "notification_queue" {
  description = "SQS notification queue URL."
}

variable "notification_queue_arn" {
  description = "SQS notification queue ARN."
  default     = ""
}

# ── Locals ────────────────────────────────────────────────────────────────────

locals {
  functions = [
    "auth-handler",
    "driver-handler",
    "provider-handler",
    "order-handler",
    "dispatch-handler",
    "notification-handler",
    "admin-handler",
    "report-generator",
    "wallet-handler",
    "cognito-trigger",
    "audit-writer",
  ]

  # Functions triggered by EventBridge (need lambda:InvokeFunction permission)
  eventbridge_triggered = toset([
    "dispatch-handler",
    "notification-handler",
    "wallet-handler",
    "audit-writer",
  ])

  # Per-function reserved concurrency (-1 = unreserved)
  reserved_concurrency = {
    "auth-handler"         = 50
    "driver-handler"       = 50
    "provider-handler"     = 50
    "order-handler"        = 100
    "dispatch-handler"     = 50
    "notification-handler" = 50
    "admin-handler"        = 20
    "report-generator"     = 10
    "wallet-handler"       = 50
    "cognito-trigger"      = 50
    "audit-writer"         = 50
  }

  # Per-function timeout in seconds
  timeouts = {
    "auth-handler"         = 30
    "driver-handler"       = 30
    "provider-handler"     = 30
    "order-handler"        = 30
    "dispatch-handler"     = 60
    "notification-handler" = 60
    "admin-handler"        = 30
    "report-generator"     = 300
    "wallet-handler"       = 30
    "cognito-trigger"      = 10
    "audit-writer"         = 30
  }

  common_env = {
    MAIN_TABLE_NAME    = var.main_table_name
    AUDIT_TABLE_NAME   = var.audit_table_name
    DOCUMENTS_BUCKET   = var.documents_bucket
    REPORTS_BUCKET     = var.reports_bucket
    EVENT_BUS_NAME     = var.event_bus_name
    NOTIFICATION_QUEUE = var.notification_queue
    AWS_REGION_NAME    = var.aws_region
    ENVIRONMENT        = var.suffix
  }
}

# ── Shared Lambda Layer ───────────────────────────────────────────────────────

data "archive_file" "common_layer" {
  type        = "zip"
  source_dir  = "${path.root}/../backend/layers/common"
  output_path = "${path.module}/common_layer.zip"
}

resource "aws_lambda_layer_version" "common" {
  layer_name          = "delivery-platform-common-${var.suffix}"
  filename            = data.archive_file.common_layer.output_path
  source_code_hash    = data.archive_file.common_layer.output_base64sha256
  compatible_runtimes = ["python3.12"]
  description         = "Shared dependencies: boto3, bcrypt, ulid-py, requests, msal"
}

# ── Placeholder function packages (real packaging handled by CI/CD) ───────────

data "archive_file" "placeholder" {
  for_each    = toset(local.functions)
  type        = "zip"
  output_path = "${path.module}/placeholder_${each.key}.zip"

  source {
    content  = "# placeholder"
    filename = "handler.py"
  }
}

# ── Lambda Functions ──────────────────────────────────────────────────────────

resource "aws_lambda_function" "fn" {
  for_each = toset(local.functions)

  function_name = "delivery-platform-${each.key}-${var.suffix}"
  role          = var.iam_roles[each.key]
  handler       = "handler.lambda_handler"
  runtime       = "python3.12"
  memory_size   = var.memory_size
  timeout       = local.timeouts[each.key]

  reserved_concurrent_executions = local.reserved_concurrency[each.key]

  layers = [aws_lambda_layer_version.common.arn]

  filename         = data.archive_file.placeholder[each.key].output_path
  source_code_hash = data.archive_file.placeholder[each.key].output_base64sha256

  environment {
    variables = local.common_env
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }
}

# ── CloudWatch Log Groups ─────────────────────────────────────────────────────

resource "aws_cloudwatch_log_group" "fn" {
  for_each          = toset(local.functions)
  name              = "/aws/lambda/delivery-platform-${each.key}-${var.suffix}"
  retention_in_days = var.log_retention_days
}

# ── EventBridge → Lambda permissions ─────────────────────────────────────────

resource "aws_lambda_permission" "eventbridge" {
  for_each = local.eventbridge_triggered

  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn[each.key].function_name
  principal     = "events.amazonaws.com"
  source_arn    = "arn:aws:events:${var.aws_region}:*:rule/delivery-platform-bus-${var.suffix}/*"
}

# ── SQS → notification-handler event source mapping ──────────────────────────

resource "aws_lambda_event_source_mapping" "notification_sqs" {
  event_source_arn                   = var.notification_queue_arn
  function_name                      = aws_lambda_function.fn["notification-handler"].arn
  batch_size                         = 10
  maximum_batching_window_in_seconds = 5
  enabled                            = true

  function_response_types = ["ReportBatchItemFailures"]
}

# ── Outputs ───────────────────────────────────────────────────────────────────

output "cognito_trigger_arn" {
  description = "ARN of the Cognito pre-token-generation trigger Lambda."
  value       = aws_lambda_function.fn["cognito-trigger"].arn
}

output "invoke_arns" {
  description = "Map of function name to invoke ARN (used by API Gateway)."
  value       = { for fn in local.functions : fn => aws_lambda_function.fn[fn].invoke_arn }
}

output "function_arns" {
  description = "Map of function name to function ARN."
  value       = { for fn in local.functions : fn => aws_lambda_function.fn[fn].arn }
}

output "layer_arn" {
  description = "ARN of the shared common Lambda layer."
  value       = aws_lambda_layer_version.common.arn
}
