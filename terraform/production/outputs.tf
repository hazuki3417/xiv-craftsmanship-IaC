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
