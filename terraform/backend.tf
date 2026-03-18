terraform {
  backend "s3" {
    # Bucket must be pre-created (see main.tf bootstrap resources).
    # When using workspaces, Terraform automatically stores state under:
    #   s3://delivery-platform-terraform-state/env:/<workspace>/delivery-platform/terraform.tfstate
    # The default workspace uses the key directly:
    #   s3://delivery-platform-terraform-state/delivery-platform/terraform.tfstate
    bucket         = "delivery-platform-terraform-state"
    key            = "delivery-platform/terraform.tfstate"
    region         = "eu-west-1"
    dynamodb_table = "delivery-platform-terraform-locks"
    encrypt        = true
  }
}
