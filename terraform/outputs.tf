output "api_gateway_url" {
  description = "Base URL of the deployed API Gateway stage."
  value       = module.api_gateway.base_url
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID."
  value       = module.cognito.user_pool_id
}

output "cognito_user_pool_client_id" {
  description = "Cognito User Pool App Client ID used by the frontend apps."
  value       = module.cognito.user_pool_client_id
  sensitive   = true
}

output "documents_bucket_name" {
  description = "Name of the S3 bucket used for driver and provider document uploads."
  value       = module.s3.documents_bucket_name
}

output "reports_bucket_name" {
  description = "Name of the S3 bucket used for generated reports."
  value       = module.s3.reports_bucket_name
}

output "frontend_bucket_name" {
  description = "Name of the S3 bucket hosting the static frontend assets."
  value       = module.s3.frontend_bucket_name
}

output "cloudfront_distribution_domain" {
  description = "CloudFront distribution domain name for the frontend."
  value       = module.cloudfront.distribution_domain
}

output "main_dynamodb_table_name" {
  description = "Name of the main DynamoDB table (single-table design)."
  value       = module.dynamodb.main_table_name
}

output "audit_dynamodb_table_name" {
  description = "Name of the immutable audit log DynamoDB table."
  value       = module.dynamodb.audit_table_name
}

output "eventbridge_bus_name" {
  description = "Name of the custom EventBridge event bus."
  value       = module.eventbridge.bus_name
}

output "notification_queue_url" {
  description = "SQS URL for the notification queue consumed by the notification Lambda."
  value       = module.sqs.notification_queue_url
}

output "notification_dlq_url" {
  description = "SQS URL for the notification dead-letter queue."
  value       = module.sqs.dlq_url
}

output "terraform_state_bucket" {
  description = "S3 bucket storing Terraform remote state."
  value       = aws_s3_bucket.terraform_state.bucket
}

output "terraform_lock_table" {
  description = "DynamoDB table used for Terraform state locking."
  value       = aws_dynamodb_table.terraform_locks.name
}
