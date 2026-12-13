# 어떤 EC2가 어떤 역할을 받고, 그 역할로 무엇을 할 수 있나?
#
# 각 WEB EC2
# └─ aws_iam_instance_profile.web → aws_iam_role.web
#    └─ CloudWatch Agent → CloudWatch에 Nginx·시스템 로그와 메모리·디스크 지표를 전송
#       권한은 CloudWatchAgentServerPolicy에서 받는다.
#
# 각 WAS EC2
# └─ aws_iam_instance_profile.was → aws_iam_role.was
#    ├─ CloudWatch Agent → CloudWatch에 앱·시스템 로그와 메모리·디스크 지표를 전송
#    │  권한은 CloudWatchAgentServerPolicy에서 받는다.
#    └─ Python 앱 → /api에서 Secrets Manager의 RDS 접속 정보를 조회
#       권한은 read-rds-secret에서 받는다. 앱은 조회한 DB 계정으로 RDS에 접속한다.
#
# 역할은 EC2에 붙는다. 위 프로그램들은 자신이 실행되는 EC2의 역할에서 AWS 자격 증명을 받는다.

# 1. 역할을 맡을 주체 — 두 역할의 신뢰 정책은 EC2 서비스에 역할을 맡을 권한을 준다.
data "aws_iam_policy_document" "ec2" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# 2. WAS EC2에 줄 역할 — 아래에서 RDS Secret 조회와 CloudWatch 전송 권한을 연결한다.
resource "aws_iam_role" "was" {
  name_prefix        = "${var.project_name}-was-"
  assume_role_policy = data.aws_iam_policy_document.ec2.json
}

# read-rds-secret을 WAS 역할에 붙인다. GetSecretValue로 읽을 수 있는 대상은
# module.rds.secret_arn이 가리키는 Secret 하나다.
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

# main.tf의 module.was가 이 프로파일을 각 WAS EC2에 연결한다.
resource "aws_iam_instance_profile" "was" {
  name_prefix = "${var.project_name}-was-"
  role        = aws_iam_role.was.name
}

# 3. WEB EC2에 줄 역할 — 아래에서 CloudWatch 전송 권한을 연결한다.
resource "aws_iam_role" "web" {
  name_prefix        = "${var.project_name}-web-"
  assume_role_policy = data.aws_iam_policy_document.ec2.json
}

# main.tf의 module.web이 이 프로파일을 각 WEB EC2에 연결한다.
resource "aws_iam_instance_profile" "web" {
  name_prefix = "${var.project_name}-web-"
  role        = aws_iam_role.web.name
}

# 서울 리전에서는 partition이 aws다. 아래 관리형 정책 ARN의 arn:aws 부분에 사용한다.
data "aws_partition" "current" {}

# 4. 두 역할에 줄 권한 — for_each가 CloudWatchAgentServerPolicy를 WEB과 WAS에 한 번씩 붙인다.
# 대표 작업은 로그 스트림 생성(CreateLogStream), 로그 쓰기(PutLogEvents),
# 지표 전송(PutMetricData)이다. main.tf는 정책을 연결한 뒤 각 EC2를 생성한다.
resource "aws_iam_role_policy_attachment" "cloudwatch" {
  for_each = {
    web = aws_iam_role.web.name
    was = aws_iam_role.was.name
  }

  role       = each.value
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
}
