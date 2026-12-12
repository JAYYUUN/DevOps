locals {
  public_protocol     = lower(var.public_alb.listener_protocol)
  public_default_port = local.public_protocol == "https" ? 443 : 80
  public_port_suffix  = var.public_alb.listener_port == local.public_default_port ? "" : ":${var.public_alb.listener_port}"
  public_web_url      = "${local.public_protocol}://${trimsuffix(aws_route53_record.public_alb.fqdn, ".")}${local.public_port_suffix}"
}

output "public_alb_dns" {
  value = module.public_alb.dns_name
}

output "web_url" {
  description = "Demo entry point on the Route 53 hostname."
  value       = local.public_web_url
}

output "api_url" {
  description = "Demo SQL probe on the Route 53 hostname."
  value       = "${local.public_web_url}/api"
}

output "web_instance_ids" {
  value = module.web.instance_ids
}

output "was_instance_ids" {
  value = module.was.instance_ids
}
