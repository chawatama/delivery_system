# ── Cognito User Pool ─────────────────────────────────────────────────────────
# One user pool with three groups (drivers, service_providers, admins),
# custom attributes (profile_status, zone_id), advanced security mode ENFORCED,
# and a pre-token-generation Lambda trigger that injects group claims into JWTs.
# (Requirements 21.5, 15.2, 12.1)

variable "environment" {
  description = "Environment name used as a suffix in resource names (e.g. staging, production)."
  type        = string
}

variable "ses_email_address" {
  description = "Verified SES email address used as the Cognito FROM address for verification emails."
  type        = string
}

variable "pre_token_generation_lambda_arn" {
  description = "ARN of the pre-token-generation Lambda trigger. Leave null to omit the trigger."
  type        = string
  default     = null
}

# ── User Pool ─────────────────────────────────────────────────────────────────

resource "aws_cognito_user_pool" "main" {
  name = "delivery-platform-${var.environment}"

  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # Password policy (Requirement 21.6 — strong passwords)
  password_policy {
    minimum_length                   = 8
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }

  # MFA — optional (users may enrol TOTP)
  mfa_configuration = "OPTIONAL"

  software_token_mfa_configuration {
    enabled = true
  }

  # Custom attributes (Section 3.2)
  schema {
    name                     = "profile_status"
    attribute_data_type      = "String"
    mutable                  = true
    required                 = false

    string_attribute_constraints {
      min_length = 0
      max_length = 50
    }
  }

  schema {
    name                     = "zone_id"
    attribute_data_type      = "String"
    mutable                  = true
    required                 = false

    string_attribute_constraints {
      min_length = 0
      max_length = 100
    }
  }

  # Pre-token-generation trigger injects group claims into JWT (Section 3.2)
  dynamic "lambda_config" {
    for_each = var.pre_token_generation_lambda_arn != null ? [1] : []
    content {
      pre_token_generation = var.pre_token_generation_lambda_arn
    }
  }

  # Email via SES (Requirement 1.2 — verification email within 60 seconds)
  email_configuration {
    email_sending_account = "DEVELOPER"
    from_email_address    = var.ses_email_address
  }

  # Email verification
  verification_message_template {
    default_email_option = "CONFIRM_WITH_LINK"
  }

  # Account recovery via email only
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Advanced security mode — handles anomalous sign-in and account lockout
  # (Requirement 21.5 — 5 consecutive failed attempts → lock for 15 minutes)
  user_pool_add_ons {
    advanced_security_mode = "ENFORCED"
  }
}

# ── App Client (public SPA / mobile-adaptive web) ─────────────────────────────

resource "aws_cognito_user_pool_client" "web" {
  name         = "delivery-platform-web-${var.environment}"
  user_pool_id = aws_cognito_user_pool.main.id

  # Public client — no client secret (SPA cannot keep secrets)
  generate_secret = false

  # Explicit auth flows (Requirement 15.2 — OAuth 2.0 bearer tokens)
  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
    "ALLOW_USER_SRP_AUTH",
  ]

  # OAuth 2.0 flows
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code", "implicit"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]

  # Callback / logout URLs — override per environment via tfvars if needed
  callback_urls = ["https://app.example.com/callback"]
  logout_urls   = ["https://app.example.com/logout"]

  supported_identity_providers = ["COGNITO"]

  # Token validity
  access_token_validity  = 1
  id_token_validity      = 1
  refresh_token_validity = 30

  token_validity_units {
    access_token  = "hours"
    id_token      = "hours"
    refresh_token = "days"
  }

  # Prevent user existence errors leaking during auth
  prevent_user_existence_errors = "ENABLED"
}

# ── Hosted UI Domain ──────────────────────────────────────────────────────────

resource "aws_cognito_user_pool_domain" "main" {
  domain       = "delivery-platform-${var.environment}"
  user_pool_id = aws_cognito_user_pool.main.id
}

# ── User Groups ───────────────────────────────────────────────────────────────

resource "aws_cognito_user_group" "drivers" {
  name         = "drivers"
  description  = "Approved delivery drivers"
  user_pool_id = aws_cognito_user_pool.main.id
}

resource "aws_cognito_user_group" "service_providers" {
  name         = "service_providers"
  description  = "Approved service providers (restaurants, stores, etc.)"
  user_pool_id = aws_cognito_user_pool.main.id
}

resource "aws_cognito_user_group" "admins" {
  name         = "admins"
  description  = "Platform administrators with full system access"
  user_pool_id = aws_cognito_user_pool.main.id
}

# ── Outputs ───────────────────────────────────────────────────────────────────

output "user_pool_id" {
  description = "ID of the Cognito user pool."
  value       = aws_cognito_user_pool.main.id
}

output "user_pool_arn" {
  description = "ARN of the Cognito user pool."
  value       = aws_cognito_user_pool.main.arn
}

output "user_pool_client_id" {
  description = "ID of the Cognito app client."
  value       = aws_cognito_user_pool_client.web.id
}

output "user_pool_endpoint" {
  description = "Endpoint of the Cognito user pool (used by API Gateway authorizer)."
  value       = aws_cognito_user_pool.main.endpoint
}

output "user_pool_domain" {
  description = "Cognito hosted UI domain prefix."
  value       = aws_cognito_user_pool_domain.main.domain
}
