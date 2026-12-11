# 각 계층 간 허용할 네트워크 통신 경로 정의
locals {
  paths = {
    public_to_web = { from = "public_alb", to = "web" }
    web_to_alb    = { from = "web", to = "internal_alb" }
    alb_to_was    = { from = "internal_alb", to = "was" }
    was_to_db     = { from = "was", to = "db" }
  }
}

# 외부 ALB, WEB, 내부 ALB, WAS, DB에 사용할 Security Group을 각각 생성
resource "aws_security_group" "tier" {
  for_each    = toset(["public_alb", "web", "internal_alb", "was", "db"])
  name_prefix = "${var.name}-${replace(each.key, "_", "-")}-"
  description = "Three-tier traffic for ${replace(each.key, "_", "-")}"
  vpc_id      = var.vpc_id
}

# 지정된 클라이언트 IP 대역에서 외부 ALB로 접근할 수 있도록 인바운드 허용
resource "aws_vpc_security_group_ingress_rule" "client" {
  for_each          = var.public_alb_client_cidrs
  security_group_id = aws_security_group.tier.public_alb.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.ports.public_alb
  to_port           = var.ports.public_alb
}

# 정의된 통신 경로에 따라 각 목적지 Security Group의 인바운드 허용
resource "aws_vpc_security_group_ingress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.to].id
  referenced_security_group_id = aws_security_group.tier[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}

# 정의된 통신 경로에 따라 각 출발지 Security Group의 아웃바운드 허용
resource "aws_vpc_security_group_egress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.from].id
  referenced_security_group_id = aws_security_group.tier[each.value.to].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}

# WEB과 WAS에서 패키지 다운로드 및 AWS API 호출 등을 위한 HTTPS 아웃바운드 허용
resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = toset(["web", "was"])
  security_group_id = aws_security_group.tier[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
