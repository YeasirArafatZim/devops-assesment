output "ecr_repository_url" {
  description = "ECR repository URL (no tag)."
  value       = aws_ecr_repository.app.repository_url
}

output "ecr_registry" {
  description = "ECR registry host for GitHub Actions variable ECR_REGISTRY."
  value       = local.ecr_registry
}

output "ecr_repository_name" {
  description = "ECR repository name for GitHub Actions variable ECR_REPOSITORY."
  value       = aws_ecr_repository.app.name
}

output "ec2_instance_id" {
  description = "EC2 instance ID for GitHub Actions variable EC2_INSTANCE_ID."
  value       = aws_instance.app.id
}

output "ec2_public_ip" {
  description = "Public IP for smoke-testing http://IP:8080/"
  value       = aws_instance.app.public_ip
}

output "application_url" {
  description = "HTTP URL for the application."
  value       = "http://${aws_instance.app.public_ip}:${var.app_port}/"
}

output "cloudwatch_log_group" {
  description = "CloudWatch log group for container logs."
  value       = aws_cloudwatch_log_group.app.name
}

output "github_actions_role_arn" {
  description = "IAM role ARN for GitHub secret AWS_ROLE_ARN."
  value       = aws_iam_role.github_actions.arn
}

output "aws_region" {
  description = "AWS region."
  value       = var.aws_region
}