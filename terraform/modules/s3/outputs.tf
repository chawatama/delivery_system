output "documents_bucket_name" {
  description = "Name of the documents S3 bucket."
  value       = aws_s3_bucket.documents.bucket
}

output "documents_bucket_arn" {
  description = "ARN of the documents S3 bucket."
  value       = aws_s3_bucket.documents.arn
}

output "reports_bucket_name" {
  description = "Name of the reports S3 bucket."
  value       = aws_s3_bucket.reports.bucket
}

output "reports_bucket_arn" {
  description = "ARN of the reports S3 bucket."
  value       = aws_s3_bucket.reports.arn
}

output "frontend_bucket_name" {
  description = "Name of the frontend static assets S3 bucket."
  value       = aws_s3_bucket.frontend.bucket
}

output "frontend_bucket_id" {
  description = "ID (name) of the frontend S3 bucket — used by the CloudFront module."
  value       = aws_s3_bucket.frontend.id
}

output "frontend_bucket_arn" {
  description = "ARN of the frontend S3 bucket — used by the CloudFront OAC policy."
  value       = aws_s3_bucket.frontend.arn
}
