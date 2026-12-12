# ============================================================
# 1. 프로젝트 공통 설정
# ============================================================

# 전체 AWS 리소스의 이름에 공통으로 사용할 프로젝트 이름
variable "project_name" {
  type = string

  # 3~22자, 영문 소문자로 시작하고 영문 소문자 또는 숫자로 끝나도록 검증
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}[a-z0-9]$", var.project_name))
    error_message = "Use 3–22 lowercase letters, digits or hyphens. Start with a letter and end with a letter or digit."
  }
}

# 인프라를 구성할 AWS 계정 ID
variable "aws_account_id" {
  type = string

  # AWS 계정 ID가 12자리 숫자인지 검증
  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Enter the 12-digit AWS account ID."
  }
}

# AWS 리소스를 생성할 리전 (기본값: 서울 리전)
variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
}

# AWS 리소스에 공통으로 적용할 태그 정보
variable "tags" {
  type    = map(string)
  default = {}
}


# ============================================================
# 2. Network 설정
# ============================================================

# VPC, AZ별 Subnet 및 NAT Gateway 구성에 필요한 설정
variable "network" {
  type = object({

    # VPC 전체 네트워크 대역
    vpc_cidr = string

    # AZ별 Public, WEB, WAS, DB Subnet의 CIDR 정의
    subnets = map(object({
      public = string
      web    = string
      was    = string
      db     = string
    }))

    # NAT Gateway 구성 방식 (single: 1개, per_az: AZ별 1개)
    nat_mode = optional(string, "single")

    # single 모드에서 NAT Gateway를 배치할 AZ
    nat_primary_az = optional(string)
  })

  # 최소 2개의 AZ를 사용하고 NAT 구성 방식이 올바른지 검증
  validation {
    condition     = length(var.network.subnets) >= 2 && contains(["single", "per_az"], var.network.nat_mode)
    error_message = "Specify at least two AZs and use single or per_az for nat_mode."
  }

  # NAT Gateway 배치 AZ가 실제 Subnet 구성에 포함된 AZ인지 검증
  validation {
    condition     = var.network.nat_primary_az == null ? true : contains(keys(var.network.subnets), var.network.nat_primary_az)
    error_message = "nat_primary_az must match one of the subnet AZ keys."
  }
}


# ============================================================
# 3. Security Group 설정
# ============================================================

# 외부 ALB에 접근할 수 있는 클라이언트 IP 대역 설정
variable "security" {
  type = object({

    # 외부 ALB의 인바운드 접근을 허용할 IPv4 CIDR 목록
    public_alb_ingress_cidrs = set(string)
  })

  # 최소 1개의 유효한 IPv4 CIDR을 지정하고 전체 대역(0.0.0.0/0)은 제한
  validation {
    condition = (
      length(var.security.public_alb_ingress_cidrs) > 0 &&
      alltrue([for cidr in var.security.public_alb_ingress_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)])
    )
    error_message = "Provide one or more restricted IPv4 CIDRs, for example your public IPv4 address with /32."
  }
}


# ============================================================
# 4. Public ALB 설정
# ============================================================

# 외부 사용자의 요청을 수신하여 WEB 서버로 전달할 ALB 설정
variable "public_alb" {
  type = object({

    # 외부 ALB에서 요청을 수신할 포트
    listener_port = number

    # 외부 ALB에서 사용할 프로토콜 (HTTP 또는 HTTPS)
    listener_protocol = string

    # WEB 서버의 정상 상태를 확인할 Health Check 경로
    health_check_path = string

    # HTTPS 사용 시 연결할 ACM 인증서 ARN
    certificate_arn = optional(string)
  })

  # Health Check 경로 형식 검증, /api 사용 제한 및 HTTPS 인증서 지정 여부 확인
  validation {
    condition = (
      can(regex("^/[a-zA-Z0-9/_-]+$", var.public_alb.health_check_path)) &&
      var.public_alb.health_check_path != "/api" &&
      (var.public_alb.listener_protocol == "HTTP" || (var.public_alb.listener_protocol == "HTTPS" && var.public_alb.certificate_arn != null))
    )
    error_message = "Use a health path other than /api and use HTTP or HTTPS with an ACM certificate ARN."
  }
}


# ============================================================
# 5. Internal ALB 설정
# ============================================================

# WEB 서버의 요청을 수신하여 WAS 서버로 전달할 내부 ALB 설정
variable "internal_alb" {
  type = object({

    # 내부 ALB에서 요청을 수신할 포트
    listener_port = number

    # WAS 서버의 정상 상태를 확인할 Health Check 경로
    health_check_path = optional(string, "/health")
  })

  # Health Check 경로의 형식을 검증하고 애플리케이션 API 경로와 분리
  validation {
    condition     = can(regex("^/[a-zA-Z0-9/_-]+$", var.internal_alb.health_check_path)) && var.internal_alb.health_check_path != "/api"
    error_message = "Use a health path such as /health or /ready, distinct from /api."
  }
}


# ============================================================
# 6. WEB 서버 설정
# ============================================================

# WEB 계층에 배치할 EC2 인스턴스의 수량, 사양 및 서비스 설정
variable "web" {
  type = object({

    # AZ당 생성할 WEB 서버 수량
    instances_per_az = optional(number, 1)

    # WEB 서버의 EC2 인스턴스 유형(CPU 및 메모리 사양)
    instance_type = string

    # WEB 서버의 루트 EBS 볼륨 용량(GiB)
    root_volume_size_gib = optional(number, 20)

    # WEB 서버에서 사용할 서비스 포트
    service_port = number

    # WEB 서버의 AMI ID (미지정 시 루트 main.tf의 기본 AMI 조회 로직 사용)
    ami_id = optional(string)
  })
}


# ============================================================
# 7. WAS 서버 설정
# ============================================================

# WAS 계층에 배치할 EC2 인스턴스의 수량, 사양 및 서비스 설정
variable "was" {
  type = object({

    # AZ당 생성할 WAS 서버 수량
    instances_per_az = optional(number, 1)

    # WAS 서버의 EC2 인스턴스 유형(CPU 및 메모리 사양)
    instance_type = string

    # WAS 서버의 루트 EBS 볼륨 용량(GiB)
    root_volume_size_gib = optional(number, 20)

    # WAS 애플리케이션에서 사용할 서비스 포트
    service_port = number

    # WAS 서버의 AMI ID (미지정 시 루트 main.tf의 기본 AMI 조회 로직 사용)
    ami_id = optional(string)
  })

  # WAS가 비특권 사용자로 실행되므로 1024 이상의 서비스 포트를 사용하도록 검증
  validation {
    condition     = var.was.service_port >= 1024
    error_message = "The WAS runs as an unprivileged user. Set service_port to 1024 or higher."
  }
}


# ============================================================
# 8. RDS 설정
# ============================================================

# RDS for MySQL의 엔진 버전, 인스턴스 사양, 스토리지 및 백업 정책 설정
variable "rds" {
  type = object({

    # MySQL 데이터베이스 엔진 버전
    engine_version = string

    # RDS 인스턴스 유형(CPU 및 메모리 사양)
    instance_class = string

    # RDS에 할당할 초기 스토리지 용량(GiB)
    allocated_storage_gib = number

    # RDS 생성 시 함께 생성할 초기 데이터베이스 이름
    db_name = optional(string, "lab")

    # RDS 마스터 사용자 계정 이름
    username = optional(string, "labadmin")

    # 데이터베이스 접속 포트
    port = optional(number, 3306)

    # Multi-AZ 기반 데이터베이스 고가용성 구성 여부
    multi_az = optional(bool, false)

    # RDS 자동 백업 보관 기간(일)
    backup_retention_days = optional(number, 1)

    # RDS 인스턴스 삭제 방지 기능 활성화 여부
    deletion_protection = optional(bool, false)

    # RDS 삭제 시 최종 스냅샷 생성 생략 여부
    skip_final_snapshot = optional(bool, true)

    # RDS 삭제 시 생성할 최종 스냅샷 이름
    final_snapshot_identifier = optional(string)
  })

  # 최종 스냅샷을 생성하도록 설정한 경우 스냅샷 이름이 지정되었는지 검증
  validation {
    condition     = var.rds.skip_final_snapshot || var.rds.final_snapshot_identifier != null
    error_message = "Provide final_snapshot_identifier if skip_final_snapshot is false."
  }

  # 데이터베이스 이름이 영문자로 시작하는 1~64자의 영문 및 숫자인지 검증
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9]{0,63}$", var.rds.db_name))
    error_message = "Use an alphanumeric database name starting with a letter."
  }
}


# ============================================================
# 9. WAF 설정
# ============================================================

# 외부 ALB에 연결할 AWS WAF의 생성 여부 설정
variable "waf" {
  type = object({

    # true: WAF 생성 및 ALB 연결 / false: WAF 미생성
    enabled = optional(bool, false)
  })

  # 별도의 WAF 설정이 없으면 기본적으로 비활성화
  default = {}
}


# ============================================================
# 10. Route 53 설정
# ============================================================

# 기존 Route 53 Public Hosted Zone을 조회하기 위한 도메인 이름
# 예: example.com
variable "domain_name" {
  type = string
}

# 외부 ALB에 Alias 레코드로 연결할 실제 서비스 도메인 이름
# 예: app.example.com
variable "record_name" {
  type = string
}
