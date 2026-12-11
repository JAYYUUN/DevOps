data "aws_route53_zone" "existing" {
  name         = var.domain_name
  private_zone = false
}

resource "aws_route53_record" "public_alb" {
  zone_id = data.aws_route53_zone.existing.zone_id
  name    = var.record_name
  type    = "A"

  alias {
    name                   = module.public_alb.dns_name
    zone_id                = module.public_alb.zone_id
    evaluate_target_health = true
  }
}
