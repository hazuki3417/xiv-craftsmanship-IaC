output "state_bucket_name" {
  description = "S3 bucket used by the Terraform backends."
  value       = aws_s3_bucket.state.bucket
}
