output "main_table_arn" {
  description = "ARN of the main DynamoDB table."
  value       = aws_dynamodb_table.main.arn
}

output "main_table_stream_arn" {
  description = "Stream ARN of the main DynamoDB table."
  value       = aws_dynamodb_table.main.stream_arn
}

output "audit_table_arn" {
  description = "ARN of the audit DynamoDB table."
  value       = aws_dynamodb_table.audit.arn
}

output "audit_table_stream_arn" {
  description = "Stream ARN of the audit DynamoDB table."
  value       = aws_dynamodb_table.audit.stream_arn
}

output "main_table_name" {
  description = "Name of the main DynamoDB table."
  value       = aws_dynamodb_table.main.name
}

output "audit_table_name" {
  description = "Name of the audit DynamoDB table."
  value       = aws_dynamodb_table.audit.name
}
