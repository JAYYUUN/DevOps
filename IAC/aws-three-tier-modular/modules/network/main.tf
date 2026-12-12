# ============================================================
# 1. 서브넷 생성 정보 및 NAT Gateway 배치 방식 정의
# ============================================================

locals {
  # 각 AZ에 생성할 서브넷 종류
  tiers = ["public", "web", "was", "db"]

  # locals : 모듈 내부에서 사용할 값이나 계산 결과를 정의하는 블록
  # local.이름 : locals에서 정의한 값을 참조하는 방식
  # [] : 여러 값을 순서대로 저장하는 목록 표현식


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

  # for : 컬렉션의 각 항목을 반복하여 새로운 값을 구성
  # az : var.subnets의 Key (예: ap-northeast-2a)
  # cidrs : 해당 AZ의 서브넷 CIDR 정보가 담긴 Value
  # tier : public, web, was, db 중 현재 반복 중인 값
  # => : Map의 Key와 Value를 구분
  # ${} : 문자열 내부에 변수 또는 표현식의 값을 삽입
  # cidrs[tier] : 현재 계층에 해당하는 CIDR 값 참조
  # merge() : 여러 Map을 하나의 Map으로 병합
  # ... : 목록의 각 요소를 함수의 개별 인자로 전달
  #
  # 생성되는 Map 예시:
  # {
  #   "public/ap-northeast-2a" = {
  #     tier = "public"
  #     az   = "ap-northeast-2a"
  #     cidr = "10.30.1.0/24"
  #   }
  #   "web/ap-northeast-2a" = {
  #     tier = "web"
  #     az   = "ap-northeast-2a"
  #     cidr = "10.30.3.0/24"
  #   }
  # }
  #
  # 위와 같은 방식으로 모든 AZ의 서브넷 생성 정보를 구성
  # AZ가 2개라면 2개 AZ × 4개 계층 = 총 8개 항목 생성


  # NAT Gateway를 1개만 생성할 경우 배치할 AZ 결정
  single_nat_az = var.nat_primary_az == null ? sort(keys(var.subnets))[0] : var.nat_primary_az

  # keys() : Map에 포함된 Key 목록 반환
  # sort() : 문자열 목록을 오름차순으로 정렬
  # [0] : 목록의 첫 번째 항목 참조
  # null : 값이 지정되지 않은 상태
  # 조건 ? 값1 : 값2 : 조건에 따라 반환할 값을 결정하는 삼항 연산자
  #
  # nat_primary_az가 지정되지 않았다면 정렬된 AZ 목록의 첫 번째 AZ 사용
  # nat_primary_az가 지정되어 있다면 해당 AZ 사용


  # NAT 설정에 따라 모든 AZ에 생성하거나 지정된 AZ에만 생성
  nat_azs = var.nat_mode == "per_az" ? toset(keys(var.subnets)) : toset([local.single_nat_az])

  # toset() : 목록 등의 값을 중복되지 않는 Set 자료형으로 변환
  # Set은 순서가 보장되지 않으며 동일한 값을 중복 저장하지 않음
  #
  # per_az 모드:
  # ["ap-northeast-2a", "ap-northeast-2c"]
  #
  # single 모드:
  # ["ap-northeast-2a"]
  #
  # 이후 EIP, NAT Gateway, Compute Route Table 생성에 사용
}


# ============================================================
# 2. VPC 생성
# ============================================================

# 전체 인프라가 배치될 VPC 생성 및 DNS 기능 활성화
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }

  # resource : 실제 인프라 리소스를 생성하고 관리하는 블록
  # aws_vpc : AWS Provider에서 정의한 리소스 유형
  # this : 해당 리소스를 Terraform 코드 내부에서 구분하기 위한 이름
  # var.이름 : 현재 모듈의 variables.tf에서 정의한 입력 변수 참조
  # tags : AWS 리소스에 부여할 Key-Value 형태의 태그
  #
  # enable_dns_support : VPC 내부 DNS 이름 해석 기능 활성화
  # enable_dns_hostnames : VPC의 DNS 호스트 이름 지원 활성화
}


# ============================================================
# 3. Subnet 생성
# ============================================================

# 각 AZ에 Public, WEB, WAS, DB 서브넷을 각각 생성
resource "aws_subnet" "this" {
  for_each          = local.subnet_specs
  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "${var.name}-${each.value.tier}-${each.value.az}" }

  # for_each : Map 또는 문자열 Set의 각 항목마다 리소스를 반복 생성
  # each.key : 현재 반복 중인 항목의 Key
  # each.value : 현재 반복 중인 항목의 Value
  # each.value.cidr : 현재 항목의 Value에 포함된 cidr 속성 참조
  # each.value.az : 현재 항목의 Value에 포함된 az 속성 참조
  #
  # aws_vpc.this.id
  # 리소스 유형.리소스 이름.속성 형태로 생성된 VPC ID 참조
  #
  # local.subnet_specs에 8개의 항목이 있다면
  # aws_subnet 리소스도 8개 생성
}


# ============================================================
# 4. Internet Gateway 생성
# ============================================================

# VPC와 외부 인터넷을 연결하기 위한 Internet Gateway 생성
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }

  # aws_vpc.this.id를 참조하므로 Terraform은 VPC가 먼저
  # 생성되어야 한다는 의존성을 자동으로 파악
  #
  # 이러한 참조 관계를 암시적 의존성(Implicit Dependency)이라고 함
}


# ============================================================
# 5. Elastic IP 생성
# ============================================================

# NAT Gateway에 할당할 고정 공인 IP(Elastic IP) 생성
resource "aws_eip" "nat" {
  for_each = local.nat_azs
  domain   = "vpc"
  tags     = { Name = "${var.name}-nat-${each.key}" }

  # local.nat_azs는 AZ 이름으로 구성된 Set
  # Set을 for_each에 사용하면 each.key와 each.value가 동일함
  #
  # single 모드 : EIP 1개 생성
  # per_az 모드 : AZ 개수만큼 EIP 생성
  #
  # domain = "vpc" : VPC에서 사용할 Elastic IP 생성
}


# ============================================================
# 6. NAT Gateway 생성
# ============================================================

# Private Subnet의 서버가 외부 인터넷에 접근할 수 있도록
# Public Subnet에 NAT Gateway 생성
resource "aws_nat_gateway" "this" {
  for_each      = local.nat_azs
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.this["public/${each.key}"].id
  tags          = { Name = "${var.name}-${each.key}" }

  # aws_eip.nat[each.key].id
  # 반복 생성된 EIP 중 현재 AZ에 해당하는 EIP ID 참조
  #
  # aws_subnet.this["public/${each.key}"].id
  # 반복 생성된 Subnet 중 현재 AZ의 Public Subnet ID 참조
  #
  # 예: each.key가 "ap-northeast-2a"인 경우
  # aws_eip.nat["ap-northeast-2a"].id
  # aws_subnet.this["public/ap-northeast-2a"].id
  #
  # [] : Map이나 반복 생성된 리소스에서 특정 Key의 항목 참조


  # Internet Gateway와 Public Subnet의 라우팅 연결이 완료된 후 생성
  depends_on = [
    aws_internet_gateway.this,
    aws_route_table_association.public
  ]

  # depends_on : 리소스 간 생성 의존성을 명시적으로 지정
  # 명시적 의존성(Explicit Dependency)이라고 함
  #
  # Terraform은 지정된 리소스의 생성 및 연결 작업이 완료된 후
  # NAT Gateway 생성 작업을 진행
}


# ============================================================
# 7. Public Route Table 생성
# ============================================================

# 외부 인터넷 통신을 Internet Gateway로 전달하는 Public Route Table 생성
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  # route : Route Table 내부에 라우팅 경로를 정의하는 중첩 블록
  # cidr_block : 트래픽의 목적지 IP 대역
  # gateway_id : 해당 트래픽을 전달할 Gateway
  #
  # 0.0.0.0/0 : 모든 IPv4 주소를 포함하는 기본 경로
  # 더 구체적인 경로가 없는 IPv4 트래픽은 Internet Gateway로 전달
  #
  # Public Route Table은 하나만 생성하여 모든 Public Subnet에서 공유
}


# ============================================================
# 8. Compute Route Table 생성
# ============================================================

# WEB/WAS의 외부 인터넷 통신을 NAT Gateway로 전달하는 Route Table 생성
resource "aws_route_table" "compute" {
  for_each = local.nat_azs
  vpc_id   = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[each.key].id
  }

  # NAT Gateway 생성 목록과 동일한 Set을 사용하여 반복 생성
  # aws_nat_gateway.this[each.key].id : 해당 AZ의 NAT Gateway ID 참조
  #
  # single 모드 : Compute Route Table 1개 생성
  # per_az 모드 : AZ 개수만큼 Compute Route Table 생성
  #
  # WEB/WAS 서버의 외부 인터넷 트래픽은 NAT Gateway로 전달
}


# ============================================================
# 9. DB Route Table 생성
# ============================================================

# DB 서브넷의 외부 인터넷 접근을 제한하기 위해
# 기본 인터넷 경로가 없는 Route Table 생성
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id

  # 별도의 route 블록을 정의하지 않음
  # AWS에서 기본적으로 생성하는 VPC 내부 local 경로는 유지
  #
  # Internet Gateway 및 NAT Gateway로 향하는 기본 경로가 없으므로
  # 현재 구성에서는 DB Subnet의 직접적인 인터넷 통신이 제한됨
  #
  # VPC 내부 통신은 가능하며 실제 접근 허용 여부는
  # Security Group 등의 보안 정책에 의해 결정됨
}


# ============================================================
# 10. Public Subnet과 Route Table 연결
# ============================================================

# 각 AZ의 Public Subnet에 Public Route Table 연결
resource "aws_route_table_association" "public" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["public/${each.key}"].id
  route_table_id = aws_route_table.public.id

  # aws_route_table_association : Subnet과 Route Table을 연결하는 리소스
  # var.subnets : AZ를 Key로 사용하는 Map
  # each.key : 현재 반복 중인 AZ 이름
  #
  # AZ가 2개라면 Association 리소스도 2개 생성
  # 각 Public Subnet에 동일한 Public Route Table 연결
}


# ============================================================
# 11. WEB/WAS Subnet과 Route Table 연결
# ============================================================

# 각 AZ의 WEB/WAS Subnet에 NAT Gateway를 사용하는 Route Table 연결
resource "aws_route_table_association" "compute" {
  for_each = {
    for key, subnet in local.subnet_specs :
    key => subnet if contains(["web", "was"], subnet.tier)
  }

  # for key, subnet : Map의 Key와 Value를 각각 변수로 지정하여 반복
  # key => subnet : 기존 Key와 Value를 새로운 Map에 저장
  # if : 조건을 만족하는 항목만 결과에 포함
  # contains() : 지정된 목록에 특정 값이 포함되어 있는지 확인
  #
  # local.subnet_specs에서 WEB과 WAS에 해당하는 항목만 추출
  #
  # 추출 결과 예시:
  # web/ap-northeast-2a
  # was/ap-northeast-2a
  # web/ap-northeast-2c
  # was/ap-northeast-2c
  #
  # AZ가 2개라면 총 4개의 Association 리소스 생성

  subnet_id = aws_subnet.this[each.key].id

  # 현재 반복 중인 Key와 동일한 Subnet 리소스의 ID 참조


  # AZ별 NAT 구성은 동일 AZ의 NAT를 사용하고
  # 단일 NAT 구성은 공통 NAT를 사용
  route_table_id = aws_route_table.compute[var.nat_mode == "per_az" ? each.value.az : local.single_nat_az].id

  # 삼항 연산자를 사용하여 참조할 Route Table의 Key 결정
  #
  # per_az 모드:
  # each.value.az를 사용하여 현재 Subnet과 동일한 AZ의 Route Table 참조
  #
  # single 모드:
  # local.single_nat_az를 사용하여 공통 Route Table 참조
}


# ============================================================
# 12. DB Subnet과 Route Table 연결
# ============================================================

# 각 AZ의 DB Subnet에 인터넷 경로가 없는 DB Route Table 연결
resource "aws_route_table_association" "db" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["db/${each.key}"].id
  route_table_id = aws_route_table.db.id

  # AZ 개수만큼 Association 리소스를 반복 생성
  # 각 AZ의 DB Subnet에 동일한 DB Route Table 연결
  #
  # DB Route Table에는 인터넷으로 향하는 기본 경로가 없으므로
  # WEB/WAS Subnet과 달리 NAT Gateway를 사용하지 않음
}
