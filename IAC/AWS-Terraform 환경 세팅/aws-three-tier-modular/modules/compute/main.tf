locals {
  instances = merge([
    for az, subnet_id in var.subnets_by_az : {
      for index in range(var.instances_per_az) : "${az}-${index + 1}" => subnet_id
    }
  ]...)
}

resource "aws_instance" "this" {
  for_each                    = local.instances
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = each.value
  vpc_security_group_ids      = [var.security_group_id]
  associate_public_ip_address = false
  iam_instance_profile        = var.iam_instance_profile
  user_data                   = var.user_data
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_size_gib
    encrypted   = true
  }

  tags = { Name = "${var.name}-${each.key}" }
}
