locals {
  paths = {
    public_to_web = { from = "public_alb", to = "web" }
    web_to_alb    = { from = "web", to = "internal_alb" }
    alb_to_was    = { from = "internal_alb", to = "was" }
    was_to_db     = { from = "was", to = "db" }
  }
}

resource "aws_security_group" "tier" {
  for_each    = toset(["public_alb", "web", "internal_alb", "was", "db"])
  name_prefix = "${var.name}-${replace(each.key, "_", "-")}-"
  description = "Three-tier traffic for ${replace(each.key, "_", "-")}"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "client" {
  for_each          = var.public_alb_client_cidrs
  security_group_id = aws_security_group.tier.public_alb.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.ports.public_alb
  to_port           = var.ports.public_alb
}

resource "aws_vpc_security_group_ingress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.to].id
  referenced_security_group_id = aws_security_group.tier[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}

resource "aws_vpc_security_group_egress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.from].id
  referenced_security_group_id = aws_security_group.tier[each.value.to].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}

resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = toset(["web", "was"])
  security_group_id = aws_security_group.tier[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
