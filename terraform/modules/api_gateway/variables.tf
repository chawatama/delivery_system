# ── Variables ─────────────────────────────────────────────────────────────────

variable "suffix" {
  description = "Workspace suffix appended to all resource names (e.g. staging, production)."
  type        = string
}

variable "aws_region" {
  description = "AWS region for the regional REST API endpoint."
  type        = string
}

variable "cognito_user_pool" {
  description = "Cognito User Pool ID used to build the authorizer provider ARN."
  type        = string
}

variable "lambda_invoke_arns" {
  description = "Map of Lambda function name to invoke ARN for API Gateway integrations."
  type        = map(string)
}

variable "stage_name" {
  description = "Primary stage name derived from the Terraform workspace (staging or production)."
  type        = string
}

variable "throttle_rate_limit" {
  description = "Default API Gateway throttle rate limit in requests per second."
  type        = number
  default     = 1000
}

variable "throttle_burst" {
  description = "Default API Gateway throttle burst limit."
  type        = number
  default     = 2000
}

variable "sp_api_key_count" {
  description = "Number of Service_Provider API keys to pre-create."
  type        = number
  default     = 10
}
