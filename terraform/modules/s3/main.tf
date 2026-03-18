# ── S3 Buckets ───────────────────────────────────────────────────────────────
# Three buckets for the delivery platform:
#   1. documents  — driver/SP document uploads and delivery photos (Req 1.5)
#   2. reports    — generated CSV/PDF reports, 7-day lifecycle (Req 8.3)
#   3. frontend   — static React build artifacts served via CloudFront (Req 20.1)
#
# All buckets: private, SSE-KMS, no public access. (Requirements 21.2)

locals {
  # Fall back to the AWS-managed aws/s3 alias when no CMK is supplied.
  kms_key_arn = var.kms_key_arn != null ? var.kms_key_arn : "alias/aws/s3"
}

# ── 1. Documents bucket ───────────────────────────────────────────────────────
# Stores: documents/drivers/{driver_id}/, documents/providers/{sp_id}/,
#         delivery_photos/orders/{order_id}/
# Pre-signed PUT/GET URLs (15-min expiry) issued by Lambda.

resource "aws_s3_bucket" "documents" {
  bucket = "delivery-platform-documents-${var.suffix}"
}

resource "aws_s3_bucket_public_access_block" "documents" {
  bucket = aws_s3_bucket.documents.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "documents" {
  bucket = aws_s3_bucket.documents.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = local.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

# ── 2. Reports bucket ─────────────────────────────────────────────────────────
# Stores: reports/drivers/, reports/providers/, reports/admin/
# Objects expire after 7 days (Requirement 8.3).

resource "aws_s3_bucket" "reports" {
  bucket = "delivery-platform-reports-${var.suffix}"
}

resource "aws_s3_bucket_public_access_block" "reports" {
  bucket = aws_s3_bucket.reports.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "reports" {
  bucket = aws_s3_bucket.reports.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = local.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "reports" {
  bucket = aws_s3_bucket.reports.id

  rule {
    id     = "expire-reports-after-7-days"
    status = "Enabled"

    expiration {
      days = 7
    }
  }
}

# ── 3. Frontend bucket ────────────────────────────────────────────────────────
# Stores static React build artifacts.
# No direct S3 access — served exclusively via CloudFront OAC.

resource "aws_s3_bucket" "frontend" {
  bucket = "delivery-platform-frontend-${var.suffix}"
}

resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = local.kms_key_arn
    }
    bucket_key_enabled = true
  }
}
