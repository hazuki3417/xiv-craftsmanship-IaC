variable "aws_region" {
  description = "AWS region for this root module."
  type        = string
  default     = "ap-northeast-1"
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the production VPC."
  type        = string
  default     = "10.42.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR."
  }
}

variable "public_subnet_cidr" {
  description = "IPv4 CIDR block for the public subnet within the VPC."
  type        = string
  default     = "10.42.1.0/24"

  validation {
    condition     = can(cidrnetmask(var.public_subnet_cidr))
    error_message = "public_subnet_cidr must be a valid IPv4 CIDR."
  }
}

variable "availability_zone" {
  description = "Availability zone for the single public subnet."
  type        = string
  default     = "ap-northeast-1a"
}
