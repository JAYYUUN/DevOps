# ALB의 DNS 주소 반환
output "dns_name" {
  value = aws_lb.this.dns_name
}

# ALB의 Hosted Zone ID 반환
output "zone_id" {
  value = aws_lb.this.zone_id
}
