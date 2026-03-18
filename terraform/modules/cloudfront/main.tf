variable "suffix" {}
variable "frontend_bucket_id" {}
variable "frontend_bucket_arn" {}
variable "frontend_domain" {}
variable "acm_certificate_arn" {
  description = "ACM certificate ARN (us-east-1) for the custom domain. Required when frontend_domain is set."
  type        = string
  default     = null
}

resource "aws_cloudfront_origin_access_control" "frontend" {
  name                              = "delivery-platform-frontend-oac-${var.suffix}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "frontend" {
  enabled             = true
  default_root_object = "index.html"
  price_class         = "PriceClass_100"

  aliases = var.frontend_domain != "" ? [var.frontend_domain] : []

  origin {
    domain_name              = "${var.frontend_bucket_id}.s3.amazonaws.com"
    origin_id                = "s3-frontend"
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-frontend"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  # SPA fallback: return index.html for 403/404
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    cloudfront_default_certificate = var.frontend_domain == ""
    acm_certificate_arn            = var.frontend_domain != "" ? var.acm_certificate_arn : null
    ssl_support_method             = var.frontend_domain != "" ? "sni-only" : null
    minimum_protocol_version       = var.frontend_domain != "" ? "TLSv1.2_2021" : null
  }
}

# Allow CloudFront OAC to read from the frontend S3 bucket
data "aws_iam_policy_document" "frontend_bucket_policy" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${var.frontend_bucket_arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.frontend.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "frontend" {
  bucket = var.frontend_bucket_id
  policy = data.aws_iam_policy_document.frontend_bucket_policy.json
}

output "distribution_domain" { value = aws_cloudfront_distribution.frontend.domain_name }
output "distribution_id"     { value = aws_cloudfront_distribution.frontend.id }
