provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Service   = "xiv-craftsmanship"
      ManagedBy = "Terraform"
    }
  }
}
