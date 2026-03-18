# ── Staging environment variable overrides ───────────────────────────────────
# Apply with:
#   terraform workspace select staging
#   terraform apply -var-file=environments/staging.tfvars

aws_region        = "eu-west-1"
ses_email_address = "noreply-staging@example.com"
alarm_email       = "ops-staging@example.com"
frontend_domain   = ""

# API Gateway throttling — relaxed for staging load tests
api_throttle_rate_limit = 500
api_throttle_burst      = 1000

# Business logic defaults
dispatch_timeout_seconds    = 300
commission_rate_percent     = 15
max_pin_retries             = 3
credit_exchange_rate        = 1.00
api_deprecation_period_days = 90
