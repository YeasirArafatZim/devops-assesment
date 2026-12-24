resource "aws_security_group" "app" {
  name_prefix = "${local.name_prefix}-app-"
  description = "Allow application HTTP traffic"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "Application HTTP"
    from_port   = var.app_port
    to_port     = var.app_port
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ingress_cidr]
  }

  egress {
    description = "All outbound (ECR, SSM, CloudWatch, package updates)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  lifecycle {
    create_before_destroy = true
  }
}