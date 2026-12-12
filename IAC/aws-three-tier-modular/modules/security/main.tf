# ============================================================
# 1. 계층 간 허용할 네트워크 통신 경로 정의
# ============================================================

locals {
  paths = {
    public_to_web = { from = "public_alb", to = "web" }
    web_to_alb    = { from = "web", to = "internal_alb" }
    alb_to_was    = { from = "internal_alb", to = "was" }
    was_to_db     = { from = "was", to = "db" }
  }

  # locals : 모듈 내부에서 사용할 값이나 계산 결과를 정의하는 블록
  # local.이름 : locals에서 정의한 값 참조
  #
  # paths는 실제 보안 규칙을 생성하는 리소스가 아니라
  # 계층 간 통신 방향을 미리 정의하는 데이터
  #
  # from : 통신을 시작하는 출발지 Security Group
  # to   : 통신을 받는 목적지 Security Group
  #
  # 예시:
  # public_to_web = {
  #   from = "public_alb"
  #   to   = "web"
  # }
  #
  # 의미:
  # Public ALB에서 WEB으로 통신 허용
}


# ============================================================
# 2. 계층별 Security Group 생성
# ============================================================

# 외부 ALB, WEB, 내부 ALB, WAS, DB에 사용할 Security Group을 각각 생성
resource "aws_security_group" "tier" {
  for_each    = toset(["public_alb", "web", "internal_alb", "was", "db"])
  name_prefix = "${var.name}-${replace(each.key, "_", "-")}-"
  description = "Three-tier traffic for ${replace(each.key, "_", "-")}"
  vpc_id      = var.vpc_id

  # resource : 실제 AWS 리소스를 생성하고 관리하는 블록
  # aws_security_group : AWS Security Group 생성 리소스
  # tier : Terraform 코드 내부에서 해당 리소스를 구분하는 이름
  #
  # for_each : 전달된 컬렉션의 각 항목마다 리소스 반복 생성
  # toset() : 문자열 목록을 중복되지 않는 Set으로 변환
  # each.key : 현재 반복 중인 Security Group 이름
  #
  # 생성 결과:
  # aws_security_group.tier["public_alb"]
  # aws_security_group.tier["web"]
  # aws_security_group.tier["internal_alb"]
  # aws_security_group.tier["was"]
  # aws_security_group.tier["db"]
  #
  # replace() : 문자열에서 지정한 문자를 다른 문자로 변경
  # "_"를 "-"로 변경하여 AWS 리소스 이름 구성
  #
  # name_prefix : 실제 Security Group 이름 앞에 사용할 접두사
  # vpc_id : Security Group을 생성할 VPC ID
}


# ============================================================
# 3. 외부 클라이언트의 Public ALB 접근 허용
# ============================================================

# 지정된 클라이언트 IP 대역에서 외부 ALB로 접근할 수 있도록 인바운드 허용
resource "aws_vpc_security_group_ingress_rule" "client" {
  for_each          = var.public_alb_client_cidrs
  security_group_id = aws_security_group.tier["public_alb"].id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.ports.public_alb
  to_port           = var.ports.public_alb

  # aws_vpc_security_group_ingress_rule : Security Group 인바운드 규칙 생성
  #
  # for_each : 허용할 CIDR 목록의 항목마다 규칙 생성
  # each.value : 현재 반복 중인 클라이언트 IP 대역
  #
  # security_group_id : 인바운드 규칙을 적용할 대상 Security Group ID
  # cidr_ipv4 : 접근을 허용할 출발지 IPv4 대역
  # ip_protocol : 허용할 프로토콜
  # from_port / to_port : 허용할 포트 범위
  #
  # aws_security_group.tier["public_alb"].id
  # Public ALB용 Security Group의 ID 참조
  #
  # 예시:
  # public_alb_client_cidrs = ["203.0.113.10/32"]
  # ports.public_alb = 443
  #
  # 결과:
  # 지정된 IP에서 Public ALB의 TCP 443 접근 허용
}


# ============================================================
# 4. 계층 간 인바운드 규칙 생성
# ============================================================

# 정의된 통신 경로에 따라 각 목적지 Security Group의 인바운드 허용
resource "aws_vpc_security_group_ingress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.to].id
  referenced_security_group_id = aws_security_group.tier[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]

  # local.paths의 각 통신 경로마다 인바운드 규칙 생성
  #
  # each.key :
  # 현재 처리 중인 통신 경로의 이름
  # 예: public_to_web
  #
  # each.value.from :
  # 출발지 Security Group 이름
  #
  # each.value.to :
  # 목적지 Security Group 이름
  #
  # security_group_id :
  # 인바운드 규칙을 적용할 목적지 Security Group ID
  #
  # referenced_security_group_id :
  # 접근을 허용할 출발지 Security Group ID
  #
  # var.ports[each.value.to] :
  # 목적지 계층에서 사용하는 서비스 포트 참조
  #
  # 예시:
  # public_to_web 처리 시
  #
  # 목적지 SG = WEB Security Group
  # 출발지 SG = Public ALB Security Group
  # 허용 포트 = WEB 서비스 포트
  #
  # 결과:
  # Public ALB SG에서 WEB SG로 들어오는 TCP 통신 허용
}


# ============================================================
# 5. 계층 간 아웃바운드 규칙 생성
# ============================================================

# 정의된 통신 경로에 따라 각 출발지 Security Group의 아웃바운드 허용
resource "aws_vpc_security_group_egress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.from].id
  referenced_security_group_id = aws_security_group.tier[each.value.to].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]

  # aws_vpc_security_group_egress_rule : Security Group 아웃바운드 규칙 생성
  #
  # for_each : local.paths의 각 통신 경로마다 규칙 생성
  #
  # security_group_id :
  # 아웃바운드 규칙을 적용할 출발지 Security Group ID
  #
  # referenced_security_group_id :
  # 통신을 허용할 목적지 Security Group ID
  #
  # from_port / to_port :
  # 목적지에서 사용하는 서비스 포트
  #
  # 인바운드 규칙과 방향이 반대인 구조
  #
  # 예시:
  # public_to_web 처리 시
  #
  # 출발지 SG = Public ALB Security Group
  # 목적지 SG = WEB Security Group
  # 허용 포트 = WEB 서비스 포트
  #
  # 결과:
  # Public ALB SG에서 WEB SG로 나가는 TCP 통신 허용
}


# ============================================================
# 6. WEB/WAS의 외부 HTTPS 통신 허용
# ============================================================

# WEB과 WAS에서 패키지 다운로드 및 AWS API 호출 등을 위한 HTTPS 아웃바운드 허용
resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = toset(["web", "was"])
  security_group_id = aws_security_group.tier[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443

  # toset(["web", "was"]) :
  # WEB과 WAS 두 개의 항목으로 Set 구성
  #
  # each.key :
  # 현재 반복 중인 Security Group 이름
  #
  # security_group_id :
  # 해당 계층에 적용할 Security Group ID
  #
  # cidr_ipv4 = "0.0.0.0/0" :
  # 모든 IPv4 목적지 대역으로의 통신 허용
  #
  # TCP 443 :
  # HTTPS 아웃바운드 통신 허용
  #
  # 결과:
  # WEB SG -> 외부 HTTPS 통신 허용
  # WAS SG -> 외부 HTTPS 통신 허용
}
