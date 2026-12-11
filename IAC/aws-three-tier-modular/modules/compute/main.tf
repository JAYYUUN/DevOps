# AZ별 서브넷 정보와 생성할 인스턴스 수량을 기반으로 EC2 생성 목록 구성
locals {
  instances = merge([
    for az, subnet_id in var.subnets_by_az : {
      for index in range(var.instances_per_az) : "${az}-${index + 1}" => subnet_id
    }
  ]...)
}

# 생성 목록을 기반으로 AZ별 EC2 인스턴스 반복 생성
resource "aws_instance" "this" {
  for_each = local.instances

  # 운영체제 이미지(AMI) 및 인스턴스 사양 지정
  ami           = var.ami_id
  instance_type = var.instance_type

  # EC2가 배치될 서브넷 및 접근 제어용 Security Group 지정
  subnet_id              = each.value
  vpc_security_group_ids = [var.security_group_id]

  # EC2에 공인 IP를 할당하지 않도록 설정
  associate_public_ip_address = false

  # EC2에서 AWS API를 호출할 수 있도록 IAM Instance Profile 연결
  iam_instance_profile = var.iam_instance_profile

  # EC2 최초 부팅 시 실행할 초기 환경 구성 스크립트 전달
  user_data = var.user_data

  # 초기 구성 스크립트가 변경되면 기존 EC2를 교체하여 새로 생성
  user_data_replace_on_change = true

  # EC2 메타데이터 접근 시 토큰 인증 방식(IMDSv2) 사용 강제
  metadata_options {
    http_tokens = "required"
  }

  # OS가 설치될 루트 EBS 볼륨의 유형, 용량 및 암호화 설정
  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_size_gib
    encrypted   = true
  }

  # 서버 역할, AZ, 인스턴스 번호를 조합하여 EC2 이름 지정
  tags = { Name = "${var.name}-${each.key}" }
}
