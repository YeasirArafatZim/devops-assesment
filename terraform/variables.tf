variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment name (staging or production)."
  type        = string

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be staging or production."
  }
}

variable "project_name" {
  description = "Short project label used in resource names."
  type        = string
  default     = "devops-assessment"
}

variable "ecr_repository_name" {
  description = "ECR repository name (must match GitHub variable ECR_REPOSITORY)."
  type        = string
  default     = "devops-assessment-api"
}

variable "github_repository" {
  description = "GitHub repository in OWNER/REPO form for OIDC trust."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
}

variable "app_port" {
  description = "TCP port exposed for the web service."
  type        = number
  default     = 8080
}

variable "allowed_ingress_cidr" {
  description = "CIDR allowed to reach the application port (use a restrictive range in production)."
  type        = string
  default     = "0.0.0.0/0"
}

variable "cloudwatch_log_retention_days" {
  description = "Retention period for application container logs in CloudWatch."
  type        = number
  default     = 7
}

variable "app_image_tag" {
  description = "ECR image tag to run on first boot. Leave empty to install Docker only (deploy later via CI)."
  type        = string
  default     = ""
}

variable "app_log_level" {
  description = "LOG_LEVEL passed to the application container."
  type        = string
  default     = "info"
}

variable "create_github_oidc_provider" {
  description = "Set false if the GitHub OIDC provider already exists in this AWS account."
  type        = bool
  default     = true
}