# 서브넷 생성에 필요한 정보와 NAT Gateway 배치 방식 정의
locals {
  # 각 AZ에 생성할 서브넷 종류
  tiers = ["public", "web", "was", "db"]

  # AZ별로 각 계층의 서브넷 이름, AZ, CIDR 정보를 구성
  subnet_specs = merge([
    for az, cidrs in var.subnets : {
      for tier in local.tiers : "${tier}/${az}" => {
        tier = tier
        az   = az
        cidr = cidrs[tier]
      }
    }
  ]...)

  # NAT Gateway를 1개만 생성할 경우 배치할 AZ 결정
  single_nat_az = var.nat_primary_az == null ? sort(keys(var.subnets))[0] : var.nat_primary_az

  # NAT 설정에 따라 모든 AZ에 생성하거나 지정된 AZ에만 생성
  nat_azs = var.nat_mode == "per_az" ? toset(keys(var.subnets)) : toset([local.single_nat_az])
}

# 전체 인프라가 배치될 VPC 생성 및 DNS 기능 활성화
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

# 각 AZ에 Public, WEB, WAS, DB 서브넷을 각각 생성
resource "aws_subnet" "this" {
  for_each          = local.subnet_specs
  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "${var.name}-${each.value.tier}-${each.value.az}" }
}

# VPC와 외부 인터넷을 연결하기 위한 Internet Gateway 생성
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

# NAT Gateway에 할당할 고정 공인 IP(Elastic IP) 생성
resource "aws_eip" "nat" {
  for_each = local.nat_azs
  domain   = "vpc"
  tags     = { Name = "${var.name}-nat-${each.key}" }
}

# Private Subnet의 서버가 외부 인터넷에 접근할 수 있도록 Public Subnet에 NAT Gateway 생성
resource "aws_nat_gateway" "this" {
  for_each      = local.nat_azs
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.this["public/${each.key}"].id
  tags          = { Name = "${var.name}-${each.key}" }

  # Internet Gateway와 Public Subnet의 라우팅 연결이 완료된 후 생성
  depends_on = [aws_internet_gateway.this, aws_route_table_association.public]
}

# 외부 인터넷 통신을 Internet Gateway로 전달하는 Public Route Table 생성
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

# WEB/WAS의 외부 인터넷 통신을 NAT Gateway로 전달하는 Private Route Table 생성
resource "aws_route_table" "compute" {
  for_each = local.nat_azs
  vpc_id   = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[each.key].id
  }
}

# DB 서브넷의 외부 인터넷 접근을 제한하기 위해 기본 인터넷 경로가 없는 Route Table 생성
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
}

# 각 AZ의 Public Subnet에 Public Route Table 연결
resource "aws_route_table_association" "public" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["public/${each.key}"].id
  route_table_id = aws_route_table.public.id
}

# 각 AZ의 WEB/WAS Subnet에 NAT Gateway를 사용하는 Private Route Table 연결
resource "aws_route_table_association" "compute" {
  for_each = {
    for key, subnet in local.subnet_specs : key => subnet if contains(["web", "was"], subnet.tier)
  }

  subnet_id = aws_subnet.this[each.key].id

  # AZ별 NAT 구성은 동일 AZ의 NAT를 사용하고, 단일 NAT 구성은 공통 NAT를 사용
  route_table_id = aws_route_table.compute[var.nat_mode == "per_az" ? each.value.az : local.single_nat_az].id
}

# 각 AZ의 DB Subnet에 인터넷 경로가 없는 DB Route Table 연결
resource "aws_route_table_association" "db" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["db/${each.key}"].id
  route_table_id = aws_route_table.db.id
}
