# AWS Network 모듈

## 1. 개요

Network 모듈은 AWS 3-Tier 아키텍처에 필요한 네트워크 환경을 구성하는 모듈이다.

루트 모듈에서 VPC CIDR, AZ별 서브넷 CIDR, NAT Gateway 구성 방식 등을 전달받아 네트워크 리소스를 생성하고, 생성된 VPC와 Subnet의 ID를 다른 모듈에서 사용할 수 있도록 반환한다.

### 주요 기능

- VPC 생성 및 DNS 기능 활성화
- AZ별 Public, WEB, WAS, DB Subnet 생성
- Internet Gateway 생성 및 VPC 연결
- Elastic IP 생성 및 NAT Gateway 연결
- 단일 NAT 또는 AZ별 NAT 구성
- 계층별 Route Table 생성 및 Subnet 연결

---

## 2. 디렉터리 구조

```text
modules/network/
├── main.tf        # 네트워크 리소스 생성 및 연결
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 네트워크 리소스 정보 반환
└── README.md
```

---

## 3. 전체 네트워크 구성

```text
                         Internet
                             |
                     Internet Gateway
                             |
+----------------------------|----------------------------+
| VPC                                                     |
|                                                         |
|   AZ-A                         AZ-C                     |
|   +----------------------+     +----------------------+  |
|   | Public Subnet        |     | Public Subnet        |  |
|   | External ALB         |     | External ALB         |  |
|   | NAT Gateway          |     | NAT Gateway (선택)   |  |
|   +----------------------+     +----------------------+  |
|                                                         |
|   +----------------------+     +----------------------+  |
|   | WEB Subnet           |     | WEB Subnet           |  |
|   | WEB EC2              |     | WEB EC2              |  |
|   +----------------------+     +----------------------+  |
|                                                         |
|   +----------------------+     +----------------------+  |
|   | WAS Subnet           |     | WAS Subnet           |  |
|   | WAS EC2              |     | WAS EC2              |  |
|   +----------------------+     +----------------------+  |
|                                                         |
|   +----------------------+     +----------------------+  |
|   | DB Subnet            |     | DB Subnet            |  |
|   | RDS 배치 영역        |     | RDS 배치 영역        |  |
|   +----------------------+     +----------------------+  |
+---------------------------------------------------------+
```

각 AZ에 동일한 종류의 서브넷을 생성하여 다중 AZ 환경을 구성한다.

WEB과 WAS는 Private Subnet에 배치하고 NAT Gateway를 통해 외부 인터넷에 접근할 수 있도록 구성한다.

DB Subnet은 외부 인터넷으로 연결되는 기본 라우팅 경로를 생성하지 않는다.

---

## 4. 입력 설정값

네트워크 구성에 필요한 실제 설정값은 루트의 `terraform.tfvars`에서 관리한다.

### 4.1. VPC 및 Subnet 설정 예시

```hcl
vpc_cidr = "10.30.0.0/16"

subnets = {
  ap-northeast-2a = {
    public = "10.30.1.0/24"
    web    = "10.30.3.0/24"
    was    = "10.30.5.0/24"
    db     = "10.30.7.0/24"
  }

  ap-northeast-2c = {
    public = "10.30.2.0/24"
    web    = "10.30.4.0/24"
    was    = "10.30.6.0/24"
    db     = "10.30.8.0/24"
  }
}

nat_mode       = "single"
nat_primary_az = "ap-northeast-2a"
```

| 설정값 | 설명 |
|---|---|
| `vpc_cidr` | VPC 전체 IP 주소 대역 |
| `subnets` | AZ별 Public, WEB, WAS, DB Subnet CIDR |
| `nat_mode` | NAT Gateway 구성 방식 |
| `nat_primary_az` | 단일 NAT Gateway를 배치할 AZ |

위 설정에서는 2개의 AZ에 각각 4개의 Subnet을 생성하므로 총 8개의 Subnet이 생성된다.

---

## 5. 네트워크 리소스 생성 과정

### 5.1. locals — 리소스 생성에 필요한 정보 가공

`locals`는 AWS 리소스를 생성하는 블록이 아니라, 입력받은 설정값을 리소스 생성에 사용하기 편리한 형태로 가공하는 블록이다.

```hcl
locals {
  tiers = ["public", "web", "was", "db"]

  subnet_specs = merge([
    for az, cidrs in var.subnets : {
      for tier in local.tiers : "${tier}/${az}" => {
        tier = tier
        az   = az
        cidr = cidrs[tier]
      }
    }
  ]...)
}
```

AZ별로 입력받은 Subnet 정보를 반복문을 통해 다음과 같은 형태로 변환한다.

```text
public/ap-northeast-2a
web/ap-northeast-2a
was/ap-northeast-2a
db/ap-northeast-2a

public/ap-northeast-2c
web/ap-northeast-2c
was/ap-northeast-2c
db/ap-northeast-2c
```

각 항목에는 Subnet 종류, AZ, CIDR 정보가 포함된다.

이렇게 가공된 정보를 `aws_subnet` 리소스의 `for_each`에 전달하여 여러 Subnet을 반복 생성한다.

따라서 Subnet마다 별도의 리소스 블록을 작성할 필요가 없다.

### 5.2. VPC 및 Subnet 생성

| 리소스 | 역할 |
|---|---|
| `aws_vpc.this` | 전체 인프라가 배치될 VPC 생성 |
| `aws_subnet.this` | AZ별, 계층별 Subnet 반복 생성 |

Subnet은 다음과 같이 생성된 VPC의 ID를 참조한다.

```hcl
vpc_id = aws_vpc.this.id
```

Terraform은 이러한 참조 관계를 통해 VPC가 먼저 생성되어야 한다는 의존성을 자동으로 파악한다.

### 5.3. Internet Gateway 생성

```hcl
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}
```

Internet Gateway는 VPC와 외부 인터넷을 연결하는 리소스이다.

단순히 Internet Gateway를 생성하는 것만으로 인터넷 통신이 가능해지는 것은 아니며, Public Subnet의 Route Table에 Internet Gateway를 향하는 경로를 추가해야 한다.

### 5.4. Elastic IP 및 NAT Gateway 생성

| 리소스 | 역할 |
|---|---|
| `aws_eip.nat` | NAT Gateway에서 사용할 고정 공인 IP 생성 |
| `aws_nat_gateway.this` | Private Subnet의 외부 인터넷 통신 처리 |

NAT Gateway는 Public Subnet에 배치되며 생성된 Elastic IP를 할당받는다.

```hcl
allocation_id = aws_eip.nat[each.key].id
subnet_id     = aws_subnet.this["public/${each.key}"].id
```

WEB과 WAS는 NAT Gateway를 통해 패키지 다운로드, 외부 API 호출 등의 인터넷 통신을 수행할 수 있다.

외부 인터넷에서 NAT Gateway를 통해 WEB과 WAS로 새로운 연결을 직접 시작할 수는 없다.

---

## 6. NAT Gateway 구성 방식

`nat_mode` 설정에 따라 NAT Gateway의 생성 개수와 배치 방식이 달라진다.

### 6.1. 단일 NAT Gateway 구성

```hcl
nat_mode       = "single"
nat_primary_az = "ap-northeast-2a"
```

```text
AZ-A WEB/WAS ----+
                 +---- NAT Gateway (AZ-A) ---- IGW ---- Internet
AZ-C WEB/WAS ----+
```

모든 AZ의 WEB/WAS Subnet이 하나의 NAT Gateway를 공유한다.

`nat_primary_az`를 지정하지 않으면 Subnet 설정에 포함된 AZ 이름을 정렬하여 첫 번째 AZ를 선택한다.

- NAT Gateway 및 Elastic IP 1개 생성
- NAT Gateway 비용 절감
- 다른 AZ에서 NAT를 이용할 경우 교차 AZ 통신 발생
- NAT가 배치된 AZ에 장애가 발생하면 다른 AZ의 외부 통신에도 영향 발생

### 6.2. AZ별 NAT Gateway 구성

```hcl
nat_mode = "per_az"
```

```text
AZ-A WEB/WAS ---- NAT Gateway (AZ-A) ----+
                                        +---- IGW ---- Internet
AZ-C WEB/WAS ---- NAT Gateway (AZ-C) ----+
```

각 AZ에 NAT Gateway를 생성하고, WEB/WAS Subnet은 자신이 위치한 AZ의 NAT Gateway를 사용한다.

- AZ별 NAT Gateway 및 Elastic IP 생성
- 교차 AZ NAT 통신 최소화
- AZ별 장애 영향 분리
- NAT Gateway 생성 개수에 따른 비용 증가

### 6.3. 구성 방식 비교

| 구분 | single | per_az |
|---|---|---|
| NAT 생성 개수 | 1개 | AZ 개수만큼 |
| NAT 사용 방식 | 모든 AZ에서 공유 | 동일 AZ의 NAT 사용 |
| 가용성 | 상대적으로 낮음 | 상대적으로 높음 |
| 비용 | 상대적으로 낮음 | 상대적으로 높음 |
| 권장 환경 | 테스트 및 비용 절감 환경 | 운영 및 고가용성 환경 |

---

## 7. Route Table 구성

Route Table은 Subnet에서 발생하는 네트워크 트래픽을 어느 경로로 전달할지 결정한다.

현재 모듈에서는 Subnet의 용도에 따라 Route Table을 구분한다.

### 7.1. Public Route Table

```hcl
route {
  cidr_block = "0.0.0.0/0"
  gateway_id = aws_internet_gateway.this.id
}
```

VPC 외부로 향하는 기본 트래픽을 Internet Gateway로 전달한다.

Public Subnet에 연결되며, 외부 ALB와 NAT Gateway가 인터넷을 사용할 수 있는 네트워크 경로를 제공한다.

### 7.2. Compute Route Table

```hcl
route {
  cidr_block     = "0.0.0.0/0"
  nat_gateway_id = aws_nat_gateway.this[each.key].id
}
```

WEB/WAS Subnet에서 외부 인터넷으로 향하는 기본 트래픽을 NAT Gateway로 전달한다.

NAT 구성 방식에 따라 하나의 Route Table을 공유하거나 AZ별 Route Table을 생성한다.

### 7.3. DB Route Table

```hcl
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
}
```

Internet Gateway 또는 NAT Gateway로 연결되는 기본 인터넷 경로를 추가하지 않는다.

AWS에서 자동으로 생성하는 VPC 내부 `local` 경로는 유지되므로 WAS와 DB 간 내부 통신은 가능하다.

### 7.4. 계층별 라우팅 정책

| Subnet | Route Table | 외부 인터넷 경로 |
|---|---|---|
| Public | public | Internet Gateway |
| WEB | compute | NAT Gateway |
| WAS | compute | NAT Gateway |
| DB | db | 없음 |

Route Table은 트래픽의 이동 경로를 결정하며, 실제 접근 허용 여부는 Security Group 등의 보안 정책에 의해 결정된다.

---

## 8. Route Table과 Subnet 연결

Route Table을 생성하는 것만으로는 해당 라우팅 정책이 Subnet에 적용되지 않는다.

`aws_route_table_association` 리소스를 사용하여 각 Subnet에 사용할 Route Table을 연결해야 한다.

| 리소스 | 연결 대상 |
|---|---|
| `aws_route_table_association.public` | Public Subnet |
| `aws_route_table_association.compute` | WEB/WAS Subnet |
| `aws_route_table_association.db` | DB Subnet |

특히 WEB/WAS Subnet의 경우 다음 코드를 통해 NAT 구성 방식에 맞는 Route Table을 선택한다.

```hcl
route_table_id = aws_route_table.compute[
  var.nat_mode == "per_az" ? each.value.az : local.single_nat_az
].id
```

- `per_az` : 해당 Subnet이 위치한 AZ의 Route Table 연결
- `single` : 단일 NAT Gateway를 사용하는 공통 Route Table 연결

---

## 9. 생성된 리소스 정보 반환

Network 모듈에서 생성된 VPC와 Subnet 정보는 `outputs.tf`를 통해 루트 모듈로 반환한다.

주요 반환값은 다음과 같다.

| 반환값 | 사용 목적 |
|---|---|
| `vpc_id` | Security Group, ALB Target Group 등의 VPC 지정 |
| `subnet_ids.public` | 외부 ALB 배치 |
| `subnet_ids.web` | WEB EC2 배치 |
| `subnet_ids.was` | WAS EC2 및 내부 ALB 배치 |
| `subnet_ids.db` | RDS Subnet Group 구성 |

루트 `main.tf`에서는 반환된 값을 다른 모듈의 입력값으로 전달한다.

```hcl
module "security" {
  source = "./modules/security"

  vpc_id = module.network.vpc_id

  # 나머지 설정 생략
}

module "web" {
  source = "./modules/compute"

  subnets_by_az = module.network.subnet_ids.web

  # 나머지 설정 생략
}
```

다른 모듈에서는 VPC ID와 Subnet ID를 직접 입력할 필요 없이 Network 모듈의 생성 결과를 참조할 수 있다.

---

## 10. 전체 리소스 생성 및 연결 흐름

```text
terraform.tfvars
        |
        v
Root variables.tf
        |
        v
Root main.tf
        |
        | 네트워크 설정값 전달
        v
modules/network/variables.tf
        |
        v
modules/network/main.tf
        |
        +-- locals : Subnet 및 NAT 생성 정보 가공
        |
        +-- VPC 생성
        |     |
        |     +-- Subnet 생성
        |     +-- Internet Gateway 생성
        |
        +-- Public Route Table 생성 및 연결
        |
        +-- Elastic IP 생성
        |     |
        |     +-- NAT Gateway 생성
        |
        +-- Compute Route Table 생성 및 연결
        |
        +-- DB Route Table 생성 및 연결
        |
        v
modules/network/outputs.tf
        |
        | VPC ID, Subnet ID 반환
        v
Root main.tf
        |
        +-- Security 모듈
        +-- Compute 모듈
        +-- ALB 모듈
        +-- RDS 모듈
```

위 흐름은 리소스 간 의존 관계를 설명하기 위한 것이다.

Terraform은 코드가 작성된 순서대로 실행하는 것이 아니라, 리소스 간 참조 관계와 `depends_on`을 기반으로 생성 순서를 결정한다.

---

## 11. 네트워크 확장 및 설정 변경

현재 Network 모듈은 반복 생성 로직을 사용하기 때문에 기존 리소스 생성 코드를 수정하지 않고도 네트워크 구성을 확장할 수 있다.

| 변경 목적 | 수정 대상 |
|---|---|
| VPC CIDR 변경 | `terraform.tfvars` |
| Subnet CIDR 변경 | `terraform.tfvars` |
| AZ 추가 | `terraform.tfvars`의 subnets |
| NAT Gateway 구성 변경 | `terraform.tfvars`의 nat_mode |
| 단일 NAT 배치 AZ 변경 | `terraform.tfvars`의 nat_primary_az |
| 새로운 Subnet 종류 추가 | Network 모듈의 variables.tf, main.tf, outputs.tf |
| 새로운 라우팅 정책 추가 | Network 모듈의 main.tf |

예를 들어 새로운 AZ를 추가하려면 `subnets`에 해당 AZ의 CIDR 정보를 추가하면 된다.

단, 기존 CIDR 변경이나 NAT 구성 변경 시 리소스가 재생성되거나 네트워크 연결이 일시적으로 중단될 수 있으므로 반드시 `terraform plan`을 통해 변경 사항을 확인해야 한다.

---

## 12. 핵심 정리

- Network 모듈은 전체 인프라의 네트워크 기반을 구성한다.
- AZ별 Subnet 정보를 가공하여 `for_each`로 반복 생성한다.
- NAT Gateway의 개수와 배치 방식은 외부 설정값으로 제어한다.
- Public, WEB/WAS, DB Subnet의 라우팅 정책을 분리한다.
- 생성된 VPC ID와 Subnet ID를 다른 모듈에 전달한다.
- 기존 생성 로직을 유지하면서 설정값 변경을 통해 네트워크를 확장할 수 있다.

## 13. 참고 공식 문서

- [AWS VPC](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html)
- [AWS Internet Gateway](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Internet_Gateway.html)
- [AWS NAT Gateway](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
- [AWS Route Table](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Route_Tables.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
