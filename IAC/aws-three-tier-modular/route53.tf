# 기존 Route 53의 Public Hosted Zone 조회
data "aws_route53_zone" "existing" {
  name         = var.domain_name
  private_zone = false
}

# 조회한 Hosted Zone에 외부 ALB를 가리키는 A 레코드 생성
resource "aws_route53_record" "public_alb" {
  zone_id = data.aws_route53_zone.existing.zone_id
  name    = var.record_name
  type    = "A"

  # ALB의 DNS 주소와 Hosted Zone ID를 참조하여 Alias 연결
  alias {
    name                   = module.public_alb.dns_name
    zone_id                = module.public_alb.zone_id
    evaluate_target_health = true
  }
}
