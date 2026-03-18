# ── API Gateway — Delivery Management Platform ────────────────────────────────
# Regional REST API with Cognito authorizer, all routes from design Section 8,
# staging + production stages, usage plans, and per-SP API keys.
# Requirements: 15.1, 15.4, 15.5, 3.3

locals {
  # Cognito user pool ARN constructed from region + pool ID
  cognito_pool_arn = "arn:aws:cognito-idp:${var.aws_region}:${data.aws_caller_identity.current.account_id}:userpool/${var.cognito_user_pool}"

  # Lambda invoke ARN shortcuts
  auth_arn     = var.lambda_invoke_arns["auth-handler"]
  driver_arn   = var.lambda_invoke_arns["driver-handler"]
  provider_arn = var.lambda_invoke_arns["provider-handler"]
  order_arn    = var.lambda_invoke_arns["order-handler"]
  admin_arn    = var.lambda_invoke_arns["admin-handler"]
  report_arn   = var.lambda_invoke_arns["report-generator"]
}

data "aws_caller_identity" "current" {}

# ── REST API ──────────────────────────────────────────────────────────────────

resource "aws_api_gateway_rest_api" "main" {
  name        = "delivery-platform-${var.suffix}"
  description = "Delivery Management Platform REST API — versioned, regional (Req 15.1, 15.5)"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  tags = {
    Name = "delivery-platform-${var.suffix}"
  }
}

# ── Cognito Authorizer (all /v1/* routes) ─────────────────────────────────────

resource "aws_api_gateway_authorizer" "cognito" {
  name                             = "cognito-authorizer-${var.suffix}"
  rest_api_id                      = aws_api_gateway_rest_api.main.id
  type                             = "COGNITO_USER_POOLS"
  identity_source                  = "method.request.header.Authorization"
  provider_arns                    = [local.cognito_pool_arn]
  authorizer_result_ttl_in_seconds = 300
}

# ── Gateway Responses (CORS headers on 401/403) ───────────────────────────────

resource "aws_api_gateway_gateway_response" "unauthorized" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  response_type = "UNAUTHORIZED"
  status_code   = "401"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'*'"
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
  }

  response_templates = {
    "application/json" = "{\"message\": $context.error.messageString}"
  }
}

resource "aws_api_gateway_gateway_response" "forbidden" {
  rest_api_id   = aws_api_gateway_rest_api.main.id
  response_type = "ACCESS_DENIED"
  status_code   = "403"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'*'"
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
  }

  response_templates = {
    "application/json" = "{\"message\": $context.error.messageString}"
  }
}

# ═════════════════════════════════════════════════════════════════════════════
# /auth  (no Cognito authorizer)
# ═════════════════════════════════════════════════════════════════════════════

resource "aws_api_gateway_resource" "auth" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "auth"
}

resource "aws_api_gateway_resource" "auth_register" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.auth.id
  path_part   = "register"
}

resource "aws_api_gateway_resource" "auth_login" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.auth.id
  path_part   = "login"
}

resource "aws_api_gateway_resource" "auth_verify_email" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.auth.id
  path_part   = "verify-email"
}

resource "aws_api_gateway_resource" "auth_refresh" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.auth.id
  path_part   = "refresh"
}


# /auth methods — no authorizer ───────────────────────────────────────────────

resource "aws_api_gateway_method" "auth_register_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.auth_register.id
  http_method      = "POST"
  authorization    = "NONE"
  api_key_required = false
}

resource "aws_api_gateway_integration" "auth_register_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.auth_register.id
  http_method             = aws_api_gateway_method.auth_register_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.auth_arn
}

resource "aws_api_gateway_method" "auth_login_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.auth_login.id
  http_method      = "POST"
  authorization    = "NONE"
  api_key_required = false
}

resource "aws_api_gateway_integration" "auth_login_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.auth_login.id
  http_method             = aws_api_gateway_method.auth_login_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.auth_arn
}

resource "aws_api_gateway_method" "auth_verify_email_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.auth_verify_email.id
  http_method      = "POST"
  authorization    = "NONE"
  api_key_required = false
}

resource "aws_api_gateway_integration" "auth_verify_email_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.auth_verify_email.id
  http_method             = aws_api_gateway_method.auth_verify_email_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.auth_arn
}

resource "aws_api_gateway_method" "auth_refresh_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.auth_refresh.id
  http_method      = "POST"
  authorization    = "NONE"
  api_key_required = false
}

resource "aws_api_gateway_integration" "auth_refresh_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.auth_refresh.id
  http_method             = aws_api_gateway_method.auth_refresh_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.auth_arn
}

# Lambda permissions — one per API-facing function ────────────────────────────
# The invoke ARN format is:
#   arn:aws:apigateway:{region}:lambda:path/2015-03-31/functions/{lambda_arn}/invocations
# We extract the Lambda function name by stripping the known prefix/suffix.

locals {
  # Map of logical name → invoke ARN for the five API-facing Lambdas
  api_lambda_invoke_arns = {
    auth-handler     = local.auth_arn
    driver-handler   = local.driver_arn
    provider-handler = local.provider_arn
    order-handler    = local.order_arn
    admin-handler    = local.admin_arn
    report-generator = local.report_arn
  }
}

resource "aws_lambda_permission" "apigw" {
  for_each = local.api_lambda_invoke_arns

  statement_id = "AllowAPIGatewayInvoke-${each.key}-${var.suffix}"
  action       = "lambda:InvokeFunction"
  # Derive function name: delivery-platform-{name}-{suffix}
  function_name = "delivery-platform-${each.key}-${var.suffix}"
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.main.execution_arn}/*/*"
}


# ═════════════════════════════════════════════════════════════════════════════
# /v1  (all sub-resources require Cognito authorizer)
# ═════════════════════════════════════════════════════════════════════════════

resource "aws_api_gateway_resource" "v1" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_rest_api.main.root_resource_id
  path_part   = "v1"
}

# ── /v1/drivers ───────────────────────────────────────────────────────────────

resource "aws_api_gateway_resource" "drivers" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.v1.id
  path_part   = "drivers"
}

resource "aws_api_gateway_resource" "drivers_me" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers.id
  path_part   = "me"
}

resource "aws_api_gateway_resource" "drivers_me_documents" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers_me.id
  path_part   = "documents"
}

resource "aws_api_gateway_resource" "drivers_me_zone" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers_me.id
  path_part   = "zone"
}

resource "aws_api_gateway_resource" "drivers_me_orders" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers_me.id
  path_part   = "orders"
}

resource "aws_api_gateway_resource" "drivers_me_wallet" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers_me.id
  path_part   = "wallet"
}

resource "aws_api_gateway_resource" "drivers_me_reports" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.drivers_me.id
  path_part   = "reports"
}

# GET /v1/drivers/me
resource "aws_api_gateway_method" "drivers_me_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me.id
  http_method             = aws_api_gateway_method.drivers_me_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# PUT /v1/drivers/me
resource "aws_api_gateway_method" "drivers_me_put" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me.id
  http_method      = "PUT"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_put" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me.id
  http_method             = aws_api_gateway_method.drivers_me_put.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# POST /v1/drivers/me/documents
resource "aws_api_gateway_method" "drivers_me_documents_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me_documents.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_documents_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me_documents.id
  http_method             = aws_api_gateway_method.drivers_me_documents_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# PUT /v1/drivers/me/zone  (Requirement 3.3 — zone change rate-limited in Lambda)
resource "aws_api_gateway_method" "drivers_me_zone_put" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me_zone.id
  http_method      = "PUT"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_zone_put" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me_zone.id
  http_method             = aws_api_gateway_method.drivers_me_zone_put.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# GET /v1/drivers/me/orders
resource "aws_api_gateway_method" "drivers_me_orders_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me_orders.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_orders_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me_orders.id
  http_method             = aws_api_gateway_method.drivers_me_orders_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# GET /v1/drivers/me/wallet
resource "aws_api_gateway_method" "drivers_me_wallet_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me_wallet.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_wallet_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me_wallet.id
  http_method             = aws_api_gateway_method.drivers_me_wallet_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.driver_arn
}

# GET /v1/drivers/me/reports
resource "aws_api_gateway_method" "drivers_me_reports_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.drivers_me_reports.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "drivers_me_reports_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.drivers_me_reports.id
  http_method             = aws_api_gateway_method.drivers_me_reports_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.report_arn
}


# ── /v1/providers ─────────────────────────────────────────────────────────────

resource "aws_api_gateway_resource" "providers" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.v1.id
  path_part   = "providers"
}

resource "aws_api_gateway_resource" "providers_me" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.providers.id
  path_part   = "me"
}

resource "aws_api_gateway_resource" "providers_me_documents" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.providers_me.id
  path_part   = "documents"
}

resource "aws_api_gateway_resource" "providers_me_credits" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.providers_me.id
  path_part   = "credits"
}

resource "aws_api_gateway_resource" "providers_me_credits_purchase" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.providers_me_credits.id
  path_part   = "purchase"
}

resource "aws_api_gateway_resource" "providers_me_reports" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.providers_me.id
  path_part   = "reports"
}

# GET /v1/providers/me
resource "aws_api_gateway_method" "providers_me_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me.id
  http_method             = aws_api_gateway_method.providers_me_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.provider_arn
}

# PUT /v1/providers/me
resource "aws_api_gateway_method" "providers_me_put" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me.id
  http_method      = "PUT"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_put" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me.id
  http_method             = aws_api_gateway_method.providers_me_put.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.provider_arn
}

# POST /v1/providers/me/documents
resource "aws_api_gateway_method" "providers_me_documents_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me_documents.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_documents_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me_documents.id
  http_method             = aws_api_gateway_method.providers_me_documents_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.provider_arn
}

# GET /v1/providers/me/credits
resource "aws_api_gateway_method" "providers_me_credits_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me_credits.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_credits_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me_credits.id
  http_method             = aws_api_gateway_method.providers_me_credits_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.provider_arn
}

# POST /v1/providers/me/credits/purchase
resource "aws_api_gateway_method" "providers_me_credits_purchase_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me_credits_purchase.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_credits_purchase_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me_credits_purchase.id
  http_method             = aws_api_gateway_method.providers_me_credits_purchase_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.provider_arn
}

# GET /v1/providers/me/reports
resource "aws_api_gateway_method" "providers_me_reports_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.providers_me_reports.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "providers_me_reports_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.providers_me_reports.id
  http_method             = aws_api_gateway_method.providers_me_reports_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.report_arn
}


# ── /v1/orders ────────────────────────────────────────────────────────────────
# Note: POST /v1/orders and GET /v1/orders/{order_id} are also listed under
# /v1/providers in the design — they share the same resource path.

resource "aws_api_gateway_resource" "orders" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.v1.id
  path_part   = "orders"
}

resource "aws_api_gateway_resource" "orders_order_id" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.orders.id
  path_part   = "{order_id}"
}

resource "aws_api_gateway_resource" "orders_order_id_accept" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.orders_order_id.id
  path_part   = "accept"
}

resource "aws_api_gateway_resource" "orders_order_id_collect" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.orders_order_id.id
  path_part   = "collect"
}

resource "aws_api_gateway_resource" "orders_order_id_deliver" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.orders_order_id.id
  path_part   = "deliver"
}

resource "aws_api_gateway_resource" "orders_order_id_cancel" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.orders_order_id.id
  path_part   = "cancel"
}

# POST /v1/orders  (SP creates order)
resource "aws_api_gateway_method" "orders_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders.id
  http_method             = aws_api_gateway_method.orders_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}

# GET /v1/orders/{order_id}  (Driver/SP/Admin)
resource "aws_api_gateway_method" "orders_order_id_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders_order_id.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_order_id_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders_order_id.id
  http_method             = aws_api_gateway_method.orders_order_id_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}

# POST /v1/orders/{order_id}/accept
resource "aws_api_gateway_method" "orders_accept_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders_order_id_accept.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_accept_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders_order_id_accept.id
  http_method             = aws_api_gateway_method.orders_accept_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}

# POST /v1/orders/{order_id}/collect
resource "aws_api_gateway_method" "orders_collect_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders_order_id_collect.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_collect_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders_order_id_collect.id
  http_method             = aws_api_gateway_method.orders_collect_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}

# POST /v1/orders/{order_id}/deliver
resource "aws_api_gateway_method" "orders_deliver_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders_order_id_deliver.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_deliver_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders_order_id_deliver.id
  http_method             = aws_api_gateway_method.orders_deliver_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}

# POST /v1/orders/{order_id}/cancel
resource "aws_api_gateway_method" "orders_cancel_post" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.orders_order_id_cancel.id
  http_method      = "POST"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "orders_cancel_post" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.orders_order_id_cancel.id
  http_method             = aws_api_gateway_method.orders_cancel_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.order_arn
}


# ── /v1/admin ─────────────────────────────────────────────────────────────────

resource "aws_api_gateway_resource" "admin" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.v1.id
  path_part   = "admin"
}

resource "aws_api_gateway_resource" "admin_users" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "users"
}

resource "aws_api_gateway_resource" "admin_users_user_id" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin_users.id
  path_part   = "{user_id}"
}

resource "aws_api_gateway_resource" "admin_users_user_id_status" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin_users_user_id.id
  path_part   = "status"
}

resource "aws_api_gateway_resource" "admin_orders" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "orders"
}

resource "aws_api_gateway_resource" "admin_audit" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "audit"
}

resource "aws_api_gateway_resource" "admin_config" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "config"
}

resource "aws_api_gateway_resource" "admin_reports" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "reports"
}

resource "aws_api_gateway_resource" "admin_metrics" {
  rest_api_id = aws_api_gateway_rest_api.main.id
  parent_id   = aws_api_gateway_resource.admin.id
  path_part   = "metrics"
}

# GET /v1/admin/users
resource "aws_api_gateway_method" "admin_users_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_users.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_users_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_users.id
  http_method             = aws_api_gateway_method.admin_users_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}

# PUT /v1/admin/users/{user_id}/status
resource "aws_api_gateway_method" "admin_users_status_put" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_users_user_id_status.id
  http_method      = "PUT"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_users_status_put" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_users_user_id_status.id
  http_method             = aws_api_gateway_method.admin_users_status_put.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}

# GET /v1/admin/orders
resource "aws_api_gateway_method" "admin_orders_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_orders.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_orders_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_orders.id
  http_method             = aws_api_gateway_method.admin_orders_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}

# GET /v1/admin/audit
resource "aws_api_gateway_method" "admin_audit_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_audit.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_audit_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_audit.id
  http_method             = aws_api_gateway_method.admin_audit_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}

# PUT /v1/admin/config
resource "aws_api_gateway_method" "admin_config_put" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_config.id
  http_method      = "PUT"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_config_put" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_config.id
  http_method             = aws_api_gateway_method.admin_config_put.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}

# GET /v1/admin/reports
resource "aws_api_gateway_method" "admin_reports_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_reports.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_reports_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_reports.id
  http_method             = aws_api_gateway_method.admin_reports_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.report_arn
}

# GET /v1/admin/metrics
resource "aws_api_gateway_method" "admin_metrics_get" {
  rest_api_id      = aws_api_gateway_rest_api.main.id
  resource_id      = aws_api_gateway_resource.admin_metrics.id
  http_method      = "GET"
  authorization    = "COGNITO_USER_POOLS"
  authorizer_id    = aws_api_gateway_authorizer.cognito.id
  api_key_required = false
}

resource "aws_api_gateway_integration" "admin_metrics_get" {
  rest_api_id             = aws_api_gateway_rest_api.main.id
  resource_id             = aws_api_gateway_resource.admin_metrics.id
  http_method             = aws_api_gateway_method.admin_metrics_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = local.admin_arn
}


# ═════════════════════════════════════════════════════════════════════════════
# Deployment — triggered whenever any resource or method changes
# ═════════════════════════════════════════════════════════════════════════════

resource "aws_api_gateway_deployment" "main" {
  rest_api_id = aws_api_gateway_rest_api.main.id

  # Force a new deployment when any method or integration changes.
  # The triggers map hashes the resource IDs of all methods and integrations.
  triggers = {
    redeployment = sha1(join(",", [
      # /auth
      aws_api_gateway_integration.auth_register_post.id,
      aws_api_gateway_integration.auth_login_post.id,
      aws_api_gateway_integration.auth_verify_email_post.id,
      aws_api_gateway_integration.auth_refresh_post.id,
      # /v1/drivers
      aws_api_gateway_integration.drivers_me_get.id,
      aws_api_gateway_integration.drivers_me_put.id,
      aws_api_gateway_integration.drivers_me_documents_post.id,
      aws_api_gateway_integration.drivers_me_zone_put.id,
      aws_api_gateway_integration.drivers_me_orders_get.id,
      aws_api_gateway_integration.drivers_me_wallet_get.id,
      aws_api_gateway_integration.drivers_me_reports_get.id,
      # /v1/providers
      aws_api_gateway_integration.providers_me_get.id,
      aws_api_gateway_integration.providers_me_put.id,
      aws_api_gateway_integration.providers_me_documents_post.id,
      aws_api_gateway_integration.providers_me_credits_get.id,
      aws_api_gateway_integration.providers_me_credits_purchase_post.id,
      aws_api_gateway_integration.providers_me_reports_get.id,
      # /v1/orders
      aws_api_gateway_integration.orders_post.id,
      aws_api_gateway_integration.orders_order_id_get.id,
      aws_api_gateway_integration.orders_accept_post.id,
      aws_api_gateway_integration.orders_collect_post.id,
      aws_api_gateway_integration.orders_deliver_post.id,
      aws_api_gateway_integration.orders_cancel_post.id,
      # /v1/admin
      aws_api_gateway_integration.admin_users_get.id,
      aws_api_gateway_integration.admin_users_status_put.id,
      aws_api_gateway_integration.admin_orders_get.id,
      aws_api_gateway_integration.admin_audit_get.id,
      aws_api_gateway_integration.admin_config_put.id,
      aws_api_gateway_integration.admin_reports_get.id,
      aws_api_gateway_integration.admin_metrics_get.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ═════════════════════════════════════════════════════════════════════════════
# Stages — staging and production (Requirement 15.5, 20.2)
# ═════════════════════════════════════════════════════════════════════════════

resource "aws_api_gateway_stage" "staging" {
  deployment_id = aws_api_gateway_deployment.main.id
  rest_api_id   = aws_api_gateway_rest_api.main.id
  stage_name    = "staging"
  description   = "Staging environment"

  # Stage variables available to Lambda via stageVariables context
  variables = {
    environment        = "staging"
    deprecation_period = "90"
    log_level          = "INFO"
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access_log_staging.arn
    format = jsonencode({
      requestId      = "$context.requestId"
      ip             = "$context.identity.sourceIp"
      caller         = "$context.identity.caller"
      user           = "$context.identity.user"
      requestTime    = "$context.requestTime"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      status         = "$context.status"
      protocol       = "$context.protocol"
      responseLength = "$context.responseLength"
    })
  }

  tags = {
    Stage = "staging"
  }
}

resource "aws_api_gateway_stage" "production" {
  deployment_id = aws_api_gateway_deployment.main.id
  rest_api_id   = aws_api_gateway_rest_api.main.id
  stage_name    = "production"
  description   = "Production environment"

  variables = {
    environment        = "production"
    deprecation_period = "90"
    log_level          = "WARN"
  }

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access_log_production.arn
    format = jsonencode({
      requestId      = "$context.requestId"
      ip             = "$context.identity.sourceIp"
      caller         = "$context.identity.caller"
      user           = "$context.identity.user"
      requestTime    = "$context.requestTime"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      status         = "$context.status"
      protocol       = "$context.protocol"
      responseLength = "$context.responseLength"
    })
  }

  tags = {
    Stage = "production"
  }
}

# CloudWatch log groups for API access logs
resource "aws_cloudwatch_log_group" "api_access_log_staging" {
  name              = "/aws/apigateway/delivery-platform-${var.suffix}/staging"
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "api_access_log_production" {
  name              = "/aws/apigateway/delivery-platform-${var.suffix}/production"
  retention_in_days = 90
}


# ═════════════════════════════════════════════════════════════════════════════
# Usage Plans and API Keys — per Service_Provider (Requirement 15.4)
# ═════════════════════════════════════════════════════════════════════════════

# Staging usage plan
resource "aws_api_gateway_usage_plan" "staging" {
  name        = "delivery-platform-sp-plan-staging-${var.suffix}"
  description = "Service_Provider usage plan — staging (Req 15.4)"

  api_stages {
    api_id = aws_api_gateway_rest_api.main.id
    stage  = aws_api_gateway_stage.staging.stage_name
  }

  throttle_settings {
    rate_limit  = var.throttle_rate_limit
    burst_limit = var.throttle_burst
  }

  quota_settings {
    limit  = 100000
    period = "MONTH"
  }
}

# Production usage plan
resource "aws_api_gateway_usage_plan" "production" {
  name        = "delivery-platform-sp-plan-production-${var.suffix}"
  description = "Service_Provider usage plan — production (Req 15.4)"

  api_stages {
    api_id = aws_api_gateway_rest_api.main.id
    stage  = aws_api_gateway_stage.production.stage_name
  }

  throttle_settings {
    rate_limit  = var.throttle_rate_limit
    burst_limit = var.throttle_burst
  }

  quota_settings {
    limit  = 1000000
    period = "MONTH"
  }
}

# API keys — one per Service_Provider slot (count = var.sp_api_key_count)
resource "aws_api_gateway_api_key" "sp" {
  count       = var.sp_api_key_count
  name        = "delivery-platform-sp-key-${count.index + 1}-${var.suffix}"
  description = "Service_Provider API key ${count.index + 1} (Req 15.2)"
  enabled     = true
}

# Attach each key to the staging usage plan
resource "aws_api_gateway_usage_plan_key" "sp_staging" {
  count         = var.sp_api_key_count
  key_id        = aws_api_gateway_api_key.sp[count.index].id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.staging.id
}

# Attach each key to the production usage plan
resource "aws_api_gateway_usage_plan_key" "sp_production" {
  count         = var.sp_api_key_count
  key_id        = aws_api_gateway_api_key.sp[count.index].id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.production.id
}

