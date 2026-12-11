# EC2 서비스가 IAM Role을 사용할 수 있도록 신뢰 정책(Trust Policy)을 생성
data "aws_iam_policy_document" "ec2" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# WAS EC2에서 사용할 IAM Role을 생성하고 위에서 정의한 신뢰 정책을 적용
resource "aws_iam_role" "was" {
  name_prefix        = "${var.project_name}-was-"
  assume_role_policy = data.aws_iam_policy_document.ec2.json
}

# WAS의 IAM Role에 Secrets Manager의 RDS 인증 정보를 조회할 수 있는 권한 부여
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

# 생성한 IAM Role을 EC2에 연결할 수 있도록 Instance Profile 생성
resource "aws_iam_instance_profile" "was" {
  name_prefix = "${var.project_name}-was-"
  role        = aws_iam_role.was.name
}
