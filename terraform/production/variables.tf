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

variable "ami_id" {
  description = "Optional pinned Ubuntu 24.04 LTS amd64 AMI ID; null uses Canonical's public SSM parameter."
  type        = string
  default     = null

  validation {
    condition     = var.ami_id == null ? true : can(regex("^ami-[0-9a-f]+$", var.ami_id))
    error_message = "ami_id must be null or a valid AMI ID."
  }
}

variable "instance_type" {
  description = "x86_64 EC2 instance type; confirm sizing with integration measurements."
  type        = string
  default     = "t3.medium"
}

variable "root_volume_size" {
  description = "Encrypted gp3 root volume size in GiB."
  type        = number
  default     = 30

  validation {
    condition     = var.root_volume_size >= 20 && var.root_volume_size <= 16384 && floor(var.root_volume_size) == var.root_volume_size
    error_message = "root_volume_size must be a whole number between 20 and 16384 GiB."
  }
}

variable "route53_zone_id" {
  description = "Existing public Route 53 hosted zone ID."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.route53_zone_id) != ""
    error_message = "route53_zone_id must not be empty."
  }
}

variable "domain_name" {
  description = "Public application hostname."
  type        = string
  default     = "xiv-craftsmanship.com"
}
