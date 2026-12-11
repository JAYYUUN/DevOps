output "dns_name" {
  value = aws_lb.this.dns_name
}

# 생성된 ALB의 ARN 반환
output "arn" {
  value = aws_lb.this.arn
}

output "zone_id" {
  value = aws_lb.this.zone_id
}
