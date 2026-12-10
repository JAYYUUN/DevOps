data "aws_iam_policy_document" "ec2" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "was" {
  name_prefix        = "${var.project_name}-was-"
  assume_role_policy = data.aws_iam_policy_document.ec2.json
}

resource "aws_iam_role_policy" "was_secret" {
  name = "read-rds-secret"
  role = aws_iam_role.was.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = module.rds.secret_arn
    }]
  })
}

resource "aws_iam_instance_profile" "was" {
  name_prefix = "${var.project_name}-was-"
  role        = aws_iam_role.was.name
}
