# ── Main table: delivery-platform-{env} ──────────────────────────────────────
# Single-table design. On-demand billing, SSE, TTL (PIN expiry), 3 GSIs,
# and DynamoDB Streams enabled. (Requirements 19.2, 20.1, 21.2)

resource "aws_dynamodb_table" "main" {
  name             = "delivery-platform-${var.environment}"
  billing_mode     = "PAY_PER_REQUEST"
  hash_key         = "PK"
  range_key        = "SK"
  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  # Key attributes
  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }

  # GSI attributes
  attribute {
    name = "GSI1PK"
    type = "S"
  }
  attribute {
    name = "GSI1SK"
    type = "S"
  }
  attribute {
    name = "GSI2PK"
    type = "S"
  }
  attribute {
    name = "GSI2SK"
    type = "S"
  }
  attribute {
    name = "GSI3PK"
    type = "S"
  }
  attribute {
    name = "GSI3SK"
    type = "S"
  }

  # GSI1 — Admin: list entities by status
  global_secondary_index {
    name            = "GSI1"
    hash_key        = "GSI1PK"
    range_key       = "GSI1SK"
    projection_type = "KEYS_ONLY"
  }

  # GSI2 — Dispatch: drivers in zone
  global_secondary_index {
    name            = "GSI2"
    hash_key        = "GSI2PK"
    range_key       = "GSI2SK"
    projection_type = "KEYS_ONLY"
  }

  # GSI3 — Dispatch: pending orders in zone
  global_secondary_index {
    name            = "GSI3"
    hash_key        = "GSI3PK"
    range_key       = "GSI3SK"
    projection_type = "KEYS_ONLY"
  }

  # TTL — used for PIN expiry only
  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  # Encryption at rest with AWS-managed key (Requirement 21.2)
  server_side_encryption {
    enabled = true
  }

  point_in_time_recovery {
    enabled = true
  }
}

# ── Audit table: delivery-platform-audit-{env} ───────────────────────────────
# Separate table to enforce no-delete IAM policy. On-demand billing, SSE,
# no TTL, streams enabled. Retained 7 years. (Requirements 17.3, 20.1, 21.2)

resource "aws_dynamodb_table" "audit" {
  name             = "delivery-platform-audit-${var.environment}"
  billing_mode     = "PAY_PER_REQUEST"
  hash_key         = "PK"
  range_key        = "SK"
  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }

  # No TTL — audit records are retained for 7 years (Requirement 17.3)

  # Encryption at rest with AWS-managed key (Requirement 21.2)
  server_side_encryption {
    enabled = true
  }

  point_in_time_recovery {
    enabled = true
  }
}
