variable "aws_region" {
  description = "Region for the state bucket and lock table."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Short project label used in resource names."
  type        = string
  default     = "devops-assessment"
}