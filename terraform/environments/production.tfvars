# ── Production environment variable overrides ─────────────────────────────────
# Apply with:
#   terraform workspace select production
#   terraform apply -var-file=environments/production.tfvars

aws_region        = "eu-west-1"
ses_email_address = "noreply@example.com"
alarm_email       = "ops@example.com"
frontend_domain   = "app.example.com"

# API Gateway throttling — higher limits for production traffic
api_throttle_rate_limit = 1000
api_throttle_burst      = 2000

# Business logic defaults
dispatch_timeout_seconds    = 300
commission_rate_percent     = 15
max_pin_retries             = 3
credit_exchange_rate        = 1.00
api_deprecation_period_days = 90
