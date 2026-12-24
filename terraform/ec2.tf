resource "aws_instance" "app" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.instance_type
  subnet_id              = data.aws_subnets.default.ids[0]
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2.name

  associate_public_ip_address = true
  monitoring                  = false

  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/templates/user_data.sh.tpl", {
    aws_region     = var.aws_region
    app_port       = var.app_port
    environment    = var.environment
    app_log_level  = var.app_log_level
    log_group_name = aws_cloudwatch_log_group.app.name
    ecr_registry   = local.ecr_registry
    ecr_repository = var.ecr_repository_name
    app_image      = local.ecr_image
    container_name = "devops-app"
    state_dir      = "/var/lib/devops-app"
  })

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  lifecycle {
    ignore_changes = [ami]
  }
}