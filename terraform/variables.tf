variable "aws_region" {
  description = "AWS region to deploy all resources into."
  type        = string
  default     = "eu-west-1"
}

variable "ses_email_address" {
  description = "Verified SES email address used as the Cognito FROM address for verification emails."
  type        = string
}

variable "frontend_domain" {
  description = "Custom domain name for the CloudFront distribution (e.g. app.example.com). Leave empty to use the default CloudFront domain."
  type        = string
  default     = ""
}

variable "acm_certificate_arn" {
  description = "ACM certificate ARN (must be in us-east-1) for the CloudFront custom domain. Required when frontend_domain is set."
  type        = string
  default     = null
}

variable "alarm_email" {
  description = "Email address that receives CloudWatch alarm notifications."
  type        = string
}

variable "api_throttle_rate_limit" {
  description = "API Gateway default throttle rate limit (requests per second)."
  type        = number
  default     = 1000
}

variable "api_throttle_burst" {
  description = "API Gateway default throttle burst limit."
  type        = number
  default     = 2000
}

variable "dispatch_timeout_seconds" {
  description = "Seconds before an unaccepted order is re-broadcast to eligible drivers."
  type        = number
  default     = 300
}

variable "commission_rate_percent" {
  description = "Default platform commission percentage applied to each order."
  type        = number
  default     = 15
}

variable "max_pin_retries" {
  description = "Maximum number of failed PIN attempts before an order is escalated to disputed."
  type        = number
  default     = 3
}

variable "credit_exchange_rate" {
  description = "Default exchange rate: 1 Credit = N currency units."
  type        = number
  default     = 1.00
}

variable "api_deprecation_period_days" {
  description = "Number of days a deprecated API version remains available after a new major version is released."
  type        = number
  default     = 90
}
