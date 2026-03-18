terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "delivery-management-platform"
      Environment = terraform.workspace
      ManagedBy   = "terraform"
    }
  }
}

locals {
  env    = terraform.workspace # "staging" or "production"
  suffix = terraform.workspace # appended to all resource names

  is_production = terraform.workspace == "production"

  # Workspace-specific overrides (merged with var file values)
  config = {
    log_retention_days    = local.is_production ? 90 : 14
    lambda_memory_mb      = local.is_production ? 512 : 256
    dynamodb_billing_mode = "PAY_PER_REQUEST"
  }
}

# ── State backend bootstrap resources ────────────────────────────────────────
# These resources must exist before the S3 backend can be used.
# Bootstrap once with: terraform init -backend=false && terraform apply -target=...
# After bootstrap, re-init with the S3 backend enabled.

resource "aws_s3_bucket" "terraform_state" {
  bucket = "delivery-platform-terraform-state"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "terraform_locks" {
  name         = "delivery-platform-terraform-locks"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  lifecycle {
    prevent_destroy = true
  }
}

# ── Shared modules ────────────────────────────────────────────────────────────

module "dynamodb" {
  source = "./modules/dynamodb"

  environment = local.env
}

module "s3" {
  source = "./modules/s3"

  suffix = local.suffix
  env    = local.env
}

module "cognito" {
  source = "./modules/cognito"

  environment                     = local.env
  ses_email_address               = var.ses_email_address
  pre_token_generation_lambda_arn = module.lambda.cognito_trigger_arn
}

module "secrets_manager" {
  source = "./modules/secrets_manager"

  suffix = local.suffix
}

module "iam" {
  source = "./modules/iam"

  suffix                  = local.suffix
  aws_region              = var.aws_region
  aws_account_id          = data.aws_caller_identity.current.account_id
  main_table_arn          = module.dynamodb.main_table_arn
  audit_table_arn         = module.dynamodb.audit_table_arn
  documents_bucket_arn    = module.s3.documents_bucket_arn
  reports_bucket_arn      = module.s3.reports_bucket_arn
  notification_secret_arn = module.secrets_manager.notification_secret_arn
  whatsapp_secret_arn     = module.secrets_manager.whatsapp_secret_arn
  payment_secret_arn      = module.secrets_manager.payment_secret_arn
  notification_queue_arn  = module.sqs.notification_queue_arn
}

module "lambda" {
  source = "./modules/lambda"

  suffix                 = local.suffix
  aws_region             = var.aws_region
  memory_size            = local.config.lambda_memory_mb
  log_retention_days     = local.config.log_retention_days
  iam_roles              = module.iam.lambda_role_arns
  main_table_name        = module.dynamodb.main_table_name
  audit_table_name       = module.dynamodb.audit_table_name
  documents_bucket       = module.s3.documents_bucket_name
  reports_bucket         = module.s3.reports_bucket_name
  event_bus_name         = module.eventbridge.bus_name
  notification_queue     = module.sqs.notification_queue_url
  notification_queue_arn = module.sqs.notification_queue_arn
}

module "api_gateway" {
  source = "./modules/api_gateway"

  suffix              = local.suffix
  aws_region          = var.aws_region
  cognito_user_pool   = module.cognito.user_pool_id
  lambda_invoke_arns  = module.lambda.invoke_arns
  stage_name          = local.env
  throttle_rate_limit = var.api_throttle_rate_limit
  throttle_burst      = var.api_throttle_burst
}

module "eventbridge" {
  source = "./modules/eventbridge"

  suffix              = local.suffix
  lambda_arns         = module.lambda.function_arns
  notification_queue  = module.sqs.notification_queue_arn
}

module "sqs" {
  source = "./modules/sqs"

  suffix = local.suffix
}

module "sns" {
  source = "./modules/sns"

  suffix = local.suffix
}

module "cloudfront" {
  source = "./modules/cloudfront"

  suffix               = local.suffix
  frontend_bucket_id   = module.s3.frontend_bucket_id
  frontend_bucket_arn  = module.s3.frontend_bucket_arn
  frontend_domain      = var.frontend_domain
  acm_certificate_arn  = var.acm_certificate_arn
}

module "cloudwatch" {
  source = "./modules/cloudwatch"

  suffix             = local.suffix
  lambda_arns        = module.lambda.function_arns
  sqs_dlq_arn        = module.sqs.dlq_arn
  log_retention_days = local.config.log_retention_days
  alarm_email        = var.alarm_email
}

# ── Data sources ──────────────────────────────────────────────────────────────

data "aws_caller_identity" "current" {}
