# 전달받은 설정에 따라 외부 또는 내부 Application Load Balancer 생성
resource "aws_lb" "this" {
  name               = var.name
  internal           = var.internal
  load_balancer_type = "application"
  security_groups    = [var.security_group_id]
  subnets            = var.subnet_ids
}

# ALB가 요청을 전달할 대상 서버들을 관리하는 Target Group 생성
resource "aws_lb_target_group" "this" {
  name_prefix = var.internal ? "was-" : "web-"
  port        = var.target_port
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = var.vpc_id

  # 대상 서버의 지정된 경로에 요청하여 HTTP 200 응답으로 정상 상태 판단
  health_check {
    path    = var.health_check_path
    matcher = "200"
  }

  # Target Group 교체 시 기존 리소스를 삭제하기 전에 새로운 리소스 생성
  lifecycle {
    create_before_destroy = true
  }
}

# ALB에서 클라이언트의 요청을 수신할 포트와 프로토콜 설정
resource "aws_lb_listener" "this" {
  load_balancer_arn = aws_lb.this.arn
  port              = var.listener_port
  protocol          = var.listener_protocol

  # HTTPS 리스너를 사용하는 경우에만 ACM 인증서 연결
  certificate_arn = var.listener_protocol == "HTTPS" ? var.certificate_arn : null

  # ALB로 들어온 요청을 지정된 Target Group으로 전달
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

# Compute 모듈에서 전달받은 EC2 인스턴스들을 Target Group에 반복 등록
resource "aws_lb_target_group_attachment" "this" {
  for_each         = var.target_ids
  target_group_arn = aws_lb_target_group.this.arn
  target_id        = each.value
}
