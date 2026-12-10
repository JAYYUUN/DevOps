output "security_group_ids" {
  value = { for tier, group in aws_security_group.tier : tier => group.id }
}
