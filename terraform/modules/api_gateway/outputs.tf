# ── Outputs ───────────────────────────────────────────────────────────────────

output "api_gateway_id" {
  description = "ID of the REST API."
  value       = aws_api_gateway_rest_api.main.id
}

output "api_gateway_arn" {
  description = "ARN of the REST API."
  value       = aws_api_gateway_rest_api.main.arn
}

output "invoke_url" {
  description = "Invoke URL for the staging stage."
  value       = aws_api_gateway_stage.staging.invoke_url
}

output "invoke_url_production" {
  description = "Invoke URL for the production stage."
  value       = aws_api_gateway_stage.production.invoke_url
}

output "base_url" {
  description = "Base URL of the active stage (used by root outputs.tf)."
  value       = var.stage_name == "production" ? aws_api_gateway_stage.production.invoke_url : aws_api_gateway_stage.staging.invoke_url
}

output "rest_api_id" {
  description = "REST API ID (alias for api_gateway_id)."
  value       = aws_api_gateway_rest_api.main.id
}

output "api_key_values" {
  description = "List of pre-created Service_Provider API key values."
  value       = [for k in aws_api_gateway_api_key.sp : k.value]
  sensitive   = true
}

output "execution_arn" {
  description = "Execution ARN of the REST API (used for Lambda permissions)."
  value       = aws_api_gateway_rest_api.main.execution_arn
}
