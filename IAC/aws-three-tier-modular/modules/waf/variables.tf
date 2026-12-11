# 생성할 WAF 이름
variable "name" {
  type = string
}

# WAF를 연결할 AWS 리소스의 ARN
variable "resource_arn" {
  type = string
}
