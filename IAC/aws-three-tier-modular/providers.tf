provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = merge(var.tags, { Project = var.project_name })
  }
}

data "aws_ssm_parameter" "al2023" {
  count = var.web.ami_id == null || var.was.ami_id == null ? 1 : 0
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
