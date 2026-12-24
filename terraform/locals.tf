locals {
  name_prefix = "${var.project_name}-${var.environment}"

  ecr_registry = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
  ecr_image    = var.app_image_tag != "" ? "${local.ecr_registry}/${var.ecr_repository_name}:${var.app_image_tag}" : ""

  log_group_name = "/${var.project_name}/${var.environment}/application"
}