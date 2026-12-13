# ============================================================
# 1. 프로젝트 공통 설정
# ============================================================

# 전체 AWS 리소스의 이름에 공통으로 사용할 프로젝트 이름
variable "project_name" {
  type = string

  # type : 변수에 입력할 수 있는 데이터의 자료형을 지정
  # string : 문자열 자료형 (예: "three-tier-lab")

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}[a-z0-9]$", var.project_name))
    error_message = "Use 3–22 lowercase letters, digits or hyphens. Start with a letter and end with a letter or digit."

    # validation : 입력값이 지정된 조건을 충족하는지 검증
    # condition : 검증 조건이며 true이면 통과, false이면 실패
    # error_message : 검증 실패 시 출력할 오류 메시지
    # regex() : 정규표현식을 사용하여 문자열의 형식을 검사
    # can() : 내부 표현식이 오류 없이 실행되면 true 반환
    #
    # 검증 조건:
    # 3~22자의 영문 소문자, 숫자, 하이픈 사용
    # 영문 소문자로 시작하고 영문 소문자 또는 숫자로 끝나야 함
  }
}

# 인프라를 구성할 AWS 계정 ID
variable "aws_account_id" {
  type = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Enter the 12-digit AWS account ID."

    # AWS 계정 ID가 정확히 12자리 숫자인지 검증
    # {12} : 앞의 패턴이 정확히 12번 반복되어야 함
  }
}

# AWS 리소스를 생성할 리전
variable "aws_region" {
  type    = string
  default = "ap-northeast-2"

  # default : terraform.tfvars에서 변수 자체를 생략했을 때 사용할 기본값
  # default가 없는 변수는 외부에서 값을 전달해야 함
}

# AWS 리소스에 공통으로 적용할 태그 정보
variable "tags" {
  type    = map(string)
  default = {}

  # map : Key와 Value의 쌍으로 구성된 자료형
  # map(string) : 모든 Value가 문자열인 Map
  # {} : 비어 있는 Map
  #
  # 입력 예시:
  # tags = {
  #   Environment = "dev"
  #   Project     = "three-tier"
  # }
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

    # NAT Gateway 구성 방식
    nat_mode = optional(string, "single")

    # single 모드에서 NAT Gateway를 배치할 AZ
    nat_primary_az = optional(string)
  })

  # object : 이름과 자료형이 정의된 여러 속성을 하나로 묶는 자료형
  # map(object({...})) : 각 Key에 동일한 구조의 Object를 저장하는 Map
  # optional() : Object 내부에서 생략할 수 있는 속성 지정
  # optional(string, "single") : 생략하면 "single" 사용
  # optional(string) : 생략하면 null 사용
  #
  # 입력 예시:
  # network = {
  #   vpc_cidr = "10.30.0.0/16"
  #   subnets = {
  #     ap-northeast-2a = {
  #       public = "10.30.1.0/24"
  #       web    = "10.30.3.0/24"
  #       was    = "10.30.5.0/24"
  #       db     = "10.30.7.0/24"
  #     }
  #   }
  # }
  #
  # 위 예시는 자료형 설명용이며 실제 검증을 통과하려면
  # 최소 2개의 AZ를 지정해야 함

  # 최소 2개의 AZ를 사용하고 NAT 구성 방식이 올바른지 검증
  validation {
    condition     = length(var.network.subnets) >= 2 && contains(["single", "per_az"], var.network.nat_mode)
    error_message = "Specify at least two AZs and use single or per_az for nat_mode."

    # length() : 문자열의 길이 또는 컬렉션의 항목 개수 반환
    # contains() : 지정한 목록에 특정 값이 포함되어 있는지 확인
    # >= : 왼쪽 값이 오른쪽 값 이상인지 비교
    # && : 양쪽 조건이 모두 true여야 통과 (AND)
    #
    # single : NAT Gateway 1개 사용
    # per_az : AZ마다 NAT Gateway 1개씩 사용
  }

  # NAT Gateway 배치 AZ가 실제 Subnet 구성에 포함되어 있는지 검증
  validation {
    condition     = var.network.nat_primary_az == null ? true : contains(keys(var.network.subnets), var.network.nat_primary_az)
    error_message = "nat_primary_az must match one of the subnet AZ keys."

    # keys() : Map 또는 Object에 포함된 Key 목록 반환
    # null : 값이 지정되지 않은 상태
    # == : 두 값이 같은지 비교
    # 조건 ? 값1 : 값2 : 조건이 true이면 값1, false이면 값2 반환
    #
    # nat_primary_az가 null이면 검증 통과
    # 값이 지정되어 있으면 subnets의 AZ 목록에 포함되어야 함
  }
}


# ============================================================
# 3. Security Group 설정
# ============================================================

# 외부 ALB에 접근할 수 있는 클라이언트 IP 대역 설정
variable "security" {
  type = object({
    public_alb_ingress_cidrs = set(string)
  })

  # set : 중복을 허용하지 않고 순서가 보장되지 않는 값의 집합
  # set(string) : 문자열로 구성된 Set
  #
  # 입력 예시:
  # security = {
  #   public_alb_ingress_cidrs = [
  #     "203.0.113.10/32",
  #     "198.51.100.0/24"
  #   ]
  # }

  # 최소 1개의 유효한 IPv4 CIDR을 지정하고 /0 대역 사용 제한
  validation {
    condition = (
      length(var.security.public_alb_ingress_cidrs) > 0 &&
      alltrue([
        for cidr in var.security.public_alb_ingress_cidrs :
        can(cidrnetmask(cidr)) &&
        try(tonumber(split("/", cidr)[1]) > 0, false)
      ])
    )
    error_message = "Provide one or more restricted IPv4 CIDRs, for example your public IPv4 address with /32."

    # for : 여러 항목을 반복하여 새로운 값을 구성하는 표현식
    # alltrue() : 목록의 모든 값이 true인지 확인
    # cidrnetmask() : IPv4 CIDR의 서브넷 마스크 반환
    # split() : 지정한 구분자를 기준으로 문자열 분리
    # tonumber() : 값을 숫자 자료형으로 변환
    # try() : 표현식을 평가하고 오류가 발생하면 다음 값 사용
    # [1] : 목록의 두 번째 항목 참조 (인덱스는 0부터 시작)
    #
    # 예: "203.0.113.10/32"
    # split("/", cidr)  -> ["203.0.113.10", "32"]
    # split("/", cidr)[1] -> "32"
    # tonumber("32") -> 32
    #
    # 모든 CIDR이 유효한 IPv4 대역이어야 하며
    # Prefix 길이가 0보다 커야 하므로 0.0.0.0/0은 허용하지 않음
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

  # number : 정수 및 소수 등 숫자를 저장하는 자료형
  # certificate_arn은 선택 입력값이며 생략하면 null 사용

  # Health Check 경로 및 Listener 프로토콜 검증
  validation {
    condition = (
      can(regex("^/[a-zA-Z0-9/_-]+$", var.public_alb.health_check_path)) &&
      var.public_alb.health_check_path != "/api" &&
      (
        var.public_alb.listener_protocol == "HTTP" ||
        (
          var.public_alb.listener_protocol == "HTTPS" &&
          var.public_alb.certificate_arn != null
        )
      )
    )
    error_message = "Use a health path other than /api and use HTTP or HTTPS with an ACM certificate ARN."

    # != : 두 값이 서로 다른지 비교
    # || : 두 조건 중 하나 이상이 true이면 통과 (OR)
    #
    # 검증 조건:
    # 1. Health Check 경로는 /로 시작하고 지정된 문자만 사용
    # 2. Health Check 경로로 /api 사용 불가
    # 3. HTTP 또는 HTTPS 프로토콜만 허용
    # 4. HTTPS 사용 시 certificate_arn이 null이면 안 됨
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

    # WAS 서버의 정상 상태를 확인할 경로 (기본값: /health)
    health_check_path = optional(string, "/health")
  })

  # Health Check 경로의 형식을 검증하고 /api 사용 제한
  validation {
    condition     = can(regex("^/[a-zA-Z0-9/_-]+$", var.internal_alb.health_check_path)) && var.internal_alb.health_check_path != "/api"
    error_message = "Use a health path such as /health or /ready, distinct from /api."
  }
}


# ============================================================
# 6. WEB 서버 설정
# ============================================================

# WEB 서버의 EC2 수량, 인스턴스 사양 및 서비스 설정
variable "web" {
  type = object({

    # AZ당 생성할 WEB 서버 수량 (기본값: 1대)
    instances_per_az = optional(number, 1)

    # WEB 서버의 EC2 인스턴스 유형
    instance_type = string

    # 루트 EBS 볼륨 용량(GiB), 기본값: 20GiB
    root_volume_size_gib = optional(number, 20)

    # WEB 서버에서 사용할 서비스 포트
    service_port = number

    # WEB 서버에 사용할 AMI ID
    ami_id = optional(string)
  })

  # optional이 없는 속성은 Object 입력 시 필수로 지정해야 함
  # optional이 있는 속성은 생략 가능
  #
  # 필수 입력: instance_type, service_port
  # 선택 입력: instances_per_az, root_volume_size_gib, ami_id
  #
  # ami_id를 생략하면 null이 전달되며
  # 루트 main.tf에서 기본 AMI를 조회하도록 구성되어 있음
}


# ============================================================
# 7. WAS 서버 설정
# ============================================================

# WAS 서버의 EC2 수량, 인스턴스 사양 및 서비스 설정
variable "was" {
  type = object({

    # AZ당 생성할 WAS 서버 수량 (기본값: 1대)
    instances_per_az = optional(number, 1)

    # WAS 서버의 EC2 인스턴스 유형
    instance_type = string

    # 루트 EBS 볼륨 용량(GiB), 기본값: 20GiB
    root_volume_size_gib = optional(number, 20)

    # WAS 애플리케이션에서 사용할 서비스 포트
    service_port = number

    # WAS 서버에 사용할 AMI ID
    ami_id = optional(string)
  })

  # WAS가 비특권 사용자로 실행되므로 서비스 포트를 1024 이상으로 제한
  validation {
    condition     = var.was.service_port >= 1024
    error_message = "The WAS runs as an unprivileged user. Set service_port to 1024 or higher."
  }
}


# ============================================================
# 8. RDS 설정
# ============================================================

# RDS for MySQL의 엔진, 인스턴스 사양, 스토리지 및 백업 정책 설정
variable "rds" {
  type = object({

    # MySQL 데이터베이스 엔진 버전
    engine_version = string

    # RDS 인스턴스 유형
    instance_class = string

    # RDS 초기 스토리지 용량(GiB)
    allocated_storage_gib = number

    # RDS 생성 시 함께 생성할 데이터베이스 이름
    db_name = optional(string, "lab")

    # RDS 마스터 사용자 계정 이름
    username = optional(string, "labadmin")

    # 데이터베이스 접속 포트
    port = optional(number, 3306)

    # Multi-AZ 고가용성 구성 여부
    multi_az = optional(bool, false)

    # RDS 자동 백업 보관 기간(일)
    backup_retention_days = optional(number, 1)

    # CloudWatch Logs에 내보낼 RDS MySQL 로그 유형. error, general, audit 중 선택한다.
    cloudwatch_log_exports = optional(set(string), [])

    # RDS 인스턴스 삭제 방지 기능 활성화 여부
    deletion_protection = optional(bool, false)

    # RDS 삭제 시 최종 스냅샷 생성 생략 여부
    skip_final_snapshot = optional(bool, true)

    # RDS 삭제 시 생성할 최종 스냅샷 이름
    final_snapshot_identifier = optional(string)
  })

  # bool : true 또는 false만 저장하는 논리 자료형
  # optional(bool, false) : 생략하면 false 사용
  # optional(bool, true) : 생략하면 true 사용
  #
  # 필수 입력: engine_version, instance_class, allocated_storage_gib
  # 나머지 속성은 선택 입력이며 생략 시 지정된 기본값 사용

  # 최종 스냅샷을 생성하는 경우 스냅샷 이름 입력 여부 검증
  validation {
    condition     = var.rds.skip_final_snapshot || var.rds.final_snapshot_identifier != null
    error_message = "Provide final_snapshot_identifier if skip_final_snapshot is false."

    # skip_final_snapshot이 true이면 검증 통과
    # false이면 final_snapshot_identifier가 null이 아니어야 함
  }

  # 데이터베이스 이름의 형식 검증
  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9]{0,63}$", var.rds.db_name))
    error_message = "Use an alphanumeric database name starting with a letter."

    # 영문자로 시작해야 하며 전체 길이는 1~64자
    # 영문 대소문자 및 숫자만 허용
  }
}


# ============================================================
# 9. WAF 설정
# ============================================================

# 외부 ALB에 연결할 AWS WAF의 생성 여부 설정
variable "waf" {
  type = object({

    # true: WAF 생성 및 ALB 연결
    # false: WAF 미생성
    enabled = optional(bool, false)
  })

  default = {}

  # Object 내부의 모든 속성이 optional이므로 빈 Object 사용 가능
  # waf 자체를 생략하면 default = {}가 적용되고
  # enabled에는 optional에서 지정한 false가 적용됨
  #
  # 최종적으로 다음과 같은 값이 구성됨:
  # waf = {
  #   enabled = false
  # }
}


# ============================================================
# 10. Route 53 설정
# ============================================================

# 기존 Route 53 Public Hosted Zone의 도메인 이름
# 예: example.com
variable "domain_name" {
  type = string

  # default가 없으므로 외부에서 반드시 값을 전달해야 함
}

# 외부 ALB에 연결할 실제 서비스 도메인 이름
# 예: app.example.com
variable "record_name" {
  type = string
}
