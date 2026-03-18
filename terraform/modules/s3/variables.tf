variable "env" {
  description = "Environment name used as a suffix in resource names (e.g. staging, production)."
  type        = string
}

variable "suffix" {
  description = "Workspace suffix appended to resource names — typically the same as env."
  type        = string
}

variable "kms_key_arn" {
  description = "ARN of the KMS key used for SSE-KMS encryption on all buckets. Defaults to the aws/s3 managed key if not provided."
  type        = string
  default     = null
}
