output "vpc_id" {
  description = "Production VPC ID."
  value       = aws_vpc.production.id
}

output "public_subnet_id" {
  description = "Public subnet for the application host."
  value       = aws_subnet.public.id
}

output "app_security_group_id" {
  description = "Security group for the application host."
  value       = aws_security_group.app.id
}

output "instance_id" {
  description = "Application EC2 instance ID for SSM operations."
  value       = aws_instance.app.id
}

output "instance_public_ip" {
  description = "Stable application public IPv4 address."
  value       = aws_eip.app.public_ip
}

output "instance_ami_id" {
  description = "AMI ID used for the application host."
  value       = aws_instance.app.ami
}

output "domain_name" {
  description = "Public application hostname."
  value       = var.domain_name
}

output "deployment_role_arn" {
  description = "GitHub Actions production deployment role ARN."
  value       = aws_iam_role.deployment.arn
}
