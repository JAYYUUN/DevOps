# 생성된 WAF의 ID 반환
output "id" {
  value = aws_wafv2_web_acl.this.id
}

# 생성된 WAF의 ARN 반환
output "arn" {
  value = aws_wafv2_web_acl.this.arn
}

# 생성된 WAF의 이름 반환
output "name" {
  value = aws_wafv2_web_acl.this.name
}
