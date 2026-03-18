variable "suffix" {}
variable "aws_region" {}
variable "aws_account_id" {}
variable "main_table_arn" {}
variable "audit_table_arn" {}
variable "documents_bucket_arn" {}
variable "reports_bucket_arn" {}
variable "notification_secret_arn" {}
variable "whatsapp_secret_arn" {}
variable "payment_secret_arn" {}
variable "notification_queue_arn" {}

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
}

# ── Assume-role trust policy shared by all Lambda functions ──────────────────

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# ── One IAM role per Lambda function (Requirement 21.3) ─────────────────────

resource "aws_iam_role" "lambda" {
  for_each           = toset(local.functions)
  name               = "delivery-platform-${each.key}-${var.suffix}"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

# Basic CloudWatch Logs execution for every function
resource "aws_iam_role_policy_attachment" "basic_execution" {
  for_each   = toset(local.functions)
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# ── Explicit Deny: no role may delete audit records (Requirement 17.4) ───────
# Applied as a standalone policy attached to every Lambda role so it cannot
# be overridden by any inline Allow statement.

resource "aws_iam_policy" "deny_audit_delete" {
  name        = "delivery-platform-deny-audit-delete-${var.suffix}"
  description = "Prevents any Lambda from deleting or overwriting audit log entries."

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DenyAuditTableMutations"
        Effect   = "Deny"
        Action   = [
          "dynamodb:DeleteItem",
          "dynamodb:UpdateItem",
        ]
        Resource = [var.audit_table_arn]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "deny_audit_delete" {
  for_each   = toset(local.functions)
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = aws_iam_policy.deny_audit_delete.arn
}

# ── Per-function least-privilege inline policies (Requirement 21.3) ──────────

# auth-handler: Cognito user management + read/write main table
resource "aws_iam_role_policy" "auth_handler" {
  name = "auth-handler-policy"
  role = aws_iam_role.lambda["auth-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBMainTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid    = "CognitoUserManagement"
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminGetUser",
          "cognito-idp:AdminUpdateUserAttributes",
          "cognito-idp:InitiateAuth",
        ]
        Resource = ["arn:aws:cognito-idp:${var.aws_region}:${var.aws_account_id}:userpool/*"]
      }
    ]
  })
}

# cognito-trigger: read/write main table for failed-login counter + EventBridge
resource "aws_iam_role_policy" "cognito_trigger" {
  name = "cognito-trigger-policy"
  role = aws_iam_role.lambda["cognito-trigger"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBFailedAttempts"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
        Resource = [var.main_table_arn]
      },
      {
        Sid      = "EventBridgeLockout"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = ["arn:aws:events:${var.aws_region}:${var.aws_account_id}:event-bus/delivery-platform-bus-${var.suffix}"]
      }
    ]
  })
}

# driver-handler: read/write main table + pre-sign S3 uploads for drivers
resource "aws_iam_role_policy" "driver_handler" {
  name = "driver-handler-policy"
  role = aws_iam_role.lambda["driver-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBMainTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid      = "S3DriverDocuments"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.documents_bucket_arn}/documents/drivers/*"]
      },
      {
        Sid      = "EventBridgeDomainEvents"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = ["arn:aws:events:${var.aws_region}:${var.aws_account_id}:event-bus/delivery-platform-bus-${var.suffix}"]
      }
    ]
  })
}

# provider-handler: read/write main table + S3 uploads + payment secrets
resource "aws_iam_role_policy" "provider_handler" {
  name = "provider-handler-policy"
  role = aws_iam_role.lambda["provider-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBMainTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:TransactWriteItems", "dynamodb:Query"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid      = "S3ProviderDocuments"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${var.documents_bucket_arn}/documents/providers/*"]
      },
      {
        Sid      = "PaymentGatewaySecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.payment_secret_arn]
      },
      {
        Sid      = "EventBridgeDomainEvents"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = ["arn:aws:events:${var.aws_region}:${var.aws_account_id}:event-bus/delivery-platform-bus-${var.suffix}"]
      }
    ]
  })
}

# order-handler: read/write/transact main table + EventBridge
resource "aws_iam_role_policy" "order_handler" {
  name = "order-handler-policy"
  role = aws_iam_role.lambda["order-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBMainTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:TransactWriteItems", "dynamodb:Query"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid      = "S3DeliveryPhotos"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = ["${var.documents_bucket_arn}/delivery_photos/*"]
      },
      {
        Sid      = "EventBridgeDomainEvents"
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = ["arn:aws:events:${var.aws_region}:${var.aws_account_id}:event-bus/delivery-platform-bus-${var.suffix}"]
      }
    ]
  })
}

# dispatch-handler: query main table (zone/driver lookup) + SQS send
resource "aws_iam_role_policy" "dispatch_handler" {
  name = "dispatch-handler-policy"
  role = aws_iam_role.lambda["dispatch-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBZoneQuery"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:Query"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid      = "SQSNotificationQueue"
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = [var.notification_queue_arn]
      }
    ]
  })
}

# notification-handler: read main table + SNS publish + Graph API + WhatsApp secrets
resource "aws_iam_role_policy" "notification_handler" {
  name = "notification-handler-policy"
  role = aws_iam_role.lambda["notification-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem"]
        Resource = [var.main_table_arn]
      },
      {
        Sid      = "SNSPublish"
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = "*"
      },
      {
        Sid      = "NotificationSecrets"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = [var.notification_secret_arn, var.whatsapp_secret_arn]
      },
      {
        Sid      = "SQSConsumeNotificationQueue"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
        Resource = [var.notification_queue_arn]
      }
    ]
  })
}

# admin-handler: read/write main table + read audit table
resource "aws_iam_role_policy" "admin_handler" {
  name = "admin-handler-policy"
  role = aws_iam_role.lambda["admin-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBMainTable"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query", "dynamodb:Scan"]
        Resource = [var.main_table_arn, "${var.main_table_arn}/index/*"]
      },
      {
        Sid      = "DynamoDBAuditTableRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:Query"]
        Resource = [var.audit_table_arn, "${var.audit_table_arn}/index/*"]
      },
      {
        Sid    = "CognitoUserManagement"
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminGetUser",
          "cognito-idp:AdminUpdateUserAttributes",
          "cognito-idp:AdminDisableUser",
          "cognito-idp:AdminEnableUser",
          "cognito-idp:AdminDeleteUser",
          "cognito-idp:ListUsers",
        ]
        Resource = ["arn:aws:cognito-idp:${var.aws_region}:${var.aws_account_id}:userpool/*"]
      },
      {
        Sid      = "CloudWatchMetrics"
        Effect   = "Allow"
        Action   = ["cloudwatch:GetMetricData", "cloudwatch:GetMetricStatistics"]
        Resource = "*"
      }
    ]
  })
}

# report-generator: read main + audit tables + read/write reports bucket
resource "aws_iam_role_policy" "report_generator" {
  name = "report-generator-policy"
  role = aws_iam_role.lambda["report-generator"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:Query", "dynamodb:Scan"]
        Resource = [
          var.main_table_arn, "${var.main_table_arn}/index/*",
          var.audit_table_arn, "${var.audit_table_arn}/index/*",
        ]
      },
      {
        Sid      = "S3ReportsBucket"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = ["${var.reports_bucket_arn}/*"]
      }
    ]
  })
}

# wallet-handler: transact writes on main table (driver earnings on delivery)
resource "aws_iam_role_policy" "wallet_handler" {
  name = "wallet-handler-policy"
  role = aws_iam_role.lambda["wallet-handler"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "DynamoDBTransact"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:TransactWriteItems"]
        Resource = [var.main_table_arn]
      }
    ]
  })
}

# audit-writer: PutItem on audit table only — no UpdateItem or DeleteItem
resource "aws_iam_role_policy" "audit_writer" {
  name = "audit-writer-policy"
  role = aws_iam_role.lambda["audit-writer"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AuditTablePutOnly"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"]
        Resource = [var.audit_table_arn]
      }
    ]
  })
}

# ── Outputs ───────────────────────────────────────────────────────────────────

output "lambda_role_arns" {
  description = "Map of Lambda function name to IAM role ARN."
  value       = { for fn in local.functions : fn => aws_iam_role.lambda[fn].arn }
}
