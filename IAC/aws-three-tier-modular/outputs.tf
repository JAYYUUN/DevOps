output "public_alb_dns" {
  value = module.public_alb.dns_name
}

output "web_url" {
  description = "Demo entry point. For HTTPS, use the custom hostname covered by the ACM certificate."
  value       = "${lower(var.public_alb.listener_protocol)}://${module.public_alb.dns_name}:${var.public_alb.listener_port}"
}

output "api_url" {
  description = "Demo SQL probe. For HTTPS, use the custom hostname covered by the ACM certificate."
  value       = "${lower(var.public_alb.listener_protocol)}://${module.public_alb.dns_name}:${var.public_alb.listener_port}/api"
}

output "web_instance_ids" {
  value = module.web.instance_ids
}

output "was_instance_ids" {
  value = module.was.instance_ids
}
