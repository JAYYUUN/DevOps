locals {
  # 8.4 또는 8.4.x에서 파라미터·옵션 그룹에 필요한 8.4를 얻는다.
  mysql_major_version = try(regex("^[0-9]+\\.[0-9]+", var.settings.engine_version), null)

  # 로그를 끌 때는 AWS 기본 그룹으로 돌아가 이전 사용자 지정 그룹을 분리한다.
  parameter_group_name = local.mysql_major_version == null ? null : coalesce(
    one(aws_db_parameter_group.general[*].name), "default.mysql${local.mysql_major_version}"
  )
  option_group_name = local.mysql_major_version == null ? null : coalesce(
    one(aws_db_option_group.audit[*].name), "default:mysql-${replace(local.mysql_major_version, ".", "-")}"
  )
}

# general을 선택하면 MySQL의 일반 쿼리 로그를 켜고 파일에 쓰도록 설정한다.
resource "aws_db_parameter_group" "general" {
  count = contains(var.settings.cloudwatch_log_exports, "general") ? 1 : 0

  name_prefix = "${var.name}-general-log-"
  family      = "mysql${local.mysql_major_version}"
  description = "Enable MySQL general logs for CloudWatch export"

  parameter {
    name  = "general_log"
    value = "1"
  }

  parameter {
    name  = "log_output"
    value = "FILE"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# audit을 선택하면 접속, 스키마 변경, 권한 변경을 기록하는 플러그인을 연결한다.
resource "aws_db_option_group" "audit" {
  count = contains(var.settings.cloudwatch_log_exports, "audit") ? 1 : 0

  name_prefix              = "${var.name}-audit-log-"
  engine_name              = "mysql"
  major_engine_version     = local.mysql_major_version
  option_group_description = "Enable MySQL audit logs for CloudWatch export"

  option {
    option_name = "MARIADB_AUDIT_PLUGIN"

    option_settings {
      name  = "SERVER_AUDIT_EVENTS"
      value = "CONNECT,QUERY_DDL,QUERY_DCL"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}
