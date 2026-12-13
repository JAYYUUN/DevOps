# RDS가 배치될 DB Subnet들을 묶어 DB Subnet Group 생성
resource "aws_db_subnet_group" "this" {
  name_prefix = "${var.name}-"
  subnet_ids  = var.subnet_ids
}

# MySQL 기반 RDS 인스턴스 생성
resource "aws_db_instance" "this" {

  # RDS 이름 및 데이터베이스 엔진 설정
  identifier_prefix = "${var.name}-"
  engine            = "mysql"
  engine_version    = var.settings.engine_version
  instance_class    = var.settings.instance_class

  # RDS가 선택한 MySQL 로그를 직접 CloudWatch Logs로 전송한다.
  enabled_cloudwatch_logs_exports = var.settings.cloudwatch_log_exports
  parameter_group_name            = local.parameter_group_name
  option_group_name               = local.option_group_name

  # 초기 데이터베이스 이름, 관리자 계정 및 접속 포트 설정
  db_name  = var.settings.db_name
  username = var.settings.username
  port     = var.settings.port

  # 관리자 비밀번호를 AWS Secrets Manager에서 자동 생성 및 관리
  manage_master_user_password = true

  # 스토리지 용량, 디스크 유형 및 암호화 설정
  allocated_storage = var.settings.allocated_storage_gib
  storage_type      = "gp3"
  storage_encrypted = true

  # RDS가 배치될 Subnet Group과 접근 제어용 Security Group 지정
  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]

  # RDS에 대한 외부 인터넷 직접 접근 차단
  publicly_accessible = false

  # Multi-AZ를 통한 데이터베이스 고가용성 구성 여부
  multi_az = var.settings.multi_az

  # 자동 백업 데이터 보관 기간 설정
  backup_retention_period = var.settings.backup_retention_days

  # 실수로 RDS가 삭제되는 것을 방지하기 위한 삭제 보호 설정
  deletion_protection = var.settings.deletion_protection

  # RDS 삭제 시 최종 스냅샷 생성 여부 및 스냅샷 이름 설정
  skip_final_snapshot       = var.settings.skip_final_snapshot
  final_snapshot_identifier = var.settings.skip_final_snapshot ? null : var.settings.final_snapshot_identifier
}
