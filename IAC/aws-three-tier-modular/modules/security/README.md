# AWS Security 모듈

## 1. 개요

Security 모듈은 AWS 3-Tier 아키텍처에서 각 계층의 네트워크 접근을 제어하는 Security Group을 생성하는 모듈이다.

각 계층에 필요한 Security Group을 생성하고, 미리 정의한 통신 경로와 외부에서 전달받은 포트 정보를 기반으로 인바운드 및 아웃바운드 규칙을 구성한다.

생성된 Security Group ID는 루트 모듈로 반환되어 ALB, EC2, RDS 등의 리소스에 연결된다.

### 주요 기능

- 계층별 Security Group 생성
- 외부 ALB에 대한 클라이언트 접근 제어
- Security Group ID 기반 계층 간 통신 허용
- 인바운드 및 아웃바운드 규칙 자동 생성
- WEB/WAS의 외부 HTTPS 통신 허용
- 필요한 통신 경로만 허용하는 최소 권한 기반 네트워크 구성

---

## 2. 디렉터리 구조

```text
modules/security/
├── main.tf        # Security Group 및 접근 제어 규칙 생성
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 Security Group ID 반환
└── README.md
```

---

## 3. 전체 보안 구성

```text
Internet
    |
    | TCP 443
    v
[Public ALB SG]
    |
    | TCP 80
    v
[WEB SG] ---------- HTTPS 443 ----------> Internet
    |
    | TCP 80
    v
[Internal ALB SG]
    |
    | TCP 8080
    v
[WAS SG] ---------- HTTPS 443 ----------> Internet
    |
    | TCP 3306
    v
[DB SG]
```

각 계층은 독립적인 Security Group을 사용하며, 필요한 계층 간 통신만 허용한다.

외부 사용자는 Public ALB에만 접근할 수 있으며, WEB, WAS, DB에 직접 접근하는 규칙은 생성하지 않는다.

위 포트는 구성 예시이며, 실제 계층별 포트는 외부에서 전달받은 `var.ports`에 의해 결정된다.

### 3.1. 계층별 접근 제어 정책

| Security Group | 인바운드 출발지 | 허용 포트 | 아웃바운드 목적지 |
|---|---|---|---|
| Public ALB | 지정된 클라이언트 CIDR | 443 | WEB |
| WEB | Public ALB SG | 80 | Internal ALB, 외부 HTTPS |
| Internal ALB | WEB SG | 80 | WAS |
| WAS | Internal ALB SG | 8080 | DB, 외부 HTTPS |
| DB | WAS SG | 3306 | 별도 신규 연결 허용 없음 |

Security Group은 Stateful 방식으로 동작하므로 허용된 요청에 대한 응답 트래픽은 별도의 반대 방향 규칙 없이 통신할 수 있다.

---

## 4. 입력 설정값

Security 모듈은 루트 모듈에서 다음과 같은 정보를 전달받는다.

| 입력 변수 | 설명 |
|---|---|
| `name` | Security Group 이름에 사용할 접두사 |
| `vpc_id` | Security Group을 생성할 VPC ID |
| `public_alb_client_cidrs` | 외부 ALB 접근을 허용할 클라이언트 IP 대역 |
| `ports` | 각 계층에서 사용하는 서비스 포트 |

### 4.1. 루트 main.tf에서 설정값 전달

```hcl
module "security" {
  source = "./modules/security"

  name   = var.project_name
  vpc_id = module.network.vpc_id

  public_alb_client_cidrs = var.public_alb_client_cidrs

  ports = {
    public_alb   = var.public_alb.listener_port
    web          = var.web.service_port
    internal_alb = var.internal_alb.listener_port
    was          = var.was.service_port
    db           = var.rds.port
  }
}
```

Network 모듈에서 생성한 VPC ID와 각 서비스의 포트 설정값을 Security 모듈에 전달한다.

이렇게 구성하면 ALB, WEB, WAS, RDS에서 사용하는 서비스 포트와 Security Group의 허용 포트를 동일한 설정값으로 관리할 수 있다.

예를 들어 WAS의 서비스 포트를 8080에서 9090으로 변경하면 Security Group에서도 해당 포트를 허용하도록 변경할 수 있다.

---

## 5. Security Group 생성 과정

### 5.1. locals — 계층 간 통신 경로 정의

```hcl
locals {
  paths = {
    public_to_web = { from = "public_alb", to = "web" }
    web_to_alb    = { from = "web", to = "internal_alb" }
    alb_to_was    = { from = "internal_alb", to = "was" }
    was_to_db     = { from = "was", to = "db" }
  }
}
```

`locals.paths`는 각 계층 간 허용할 통신 경로를 정의한다.

이 블록 자체가 Security Group이나 접근 제어 규칙을 생성하는 것은 아니다.

이후 인바운드 및 아웃바운드 규칙을 반복 생성할 때 사용할 정보를 미리 정의하는 역할을 한다.

| 경로 이름 | 출발지(from) | 목적지(to) |
|---|---|---|
| public_to_web | Public ALB | WEB |
| web_to_alb | WEB | Internal ALB |
| alb_to_was | Internal ALB | WAS |
| was_to_db | WAS | DB |

하나의 통신 경로를 정의하면 해당 경로를 기반으로 출발지의 아웃바운드 규칙과 목적지의 인바운드 규칙을 각각 생성한다.

### 5.2. 계층별 Security Group 생성

```hcl
resource "aws_security_group" "tier" {
  for_each = toset([
    "public_alb",
    "web",
    "internal_alb",
    "was",
    "db"
  ])

  name_prefix = "${var.name}-${replace(each.key, "_", "-")}-"
  description = "Three-tier traffic for ${replace(each.key, "_", "-")}"
  vpc_id      = var.vpc_id
}
```

`for_each`를 사용하여 하나의 리소스 블록으로 총 5개의 Security Group을 생성한다.

```text
aws_security_group.tier
    |
    +-- public_alb
    +-- web
    +-- internal_alb
    +-- was
    +-- db
```

생성된 Security Group은 다음과 같이 이름을 기준으로 참조할 수 있다.

```hcl
aws_security_group.tier.public_alb.id
aws_security_group.tier.web.id
aws_security_group.tier.internal_alb.id
aws_security_group.tier.was.id
aws_security_group.tier.db.id
```

Security Group을 생성하는 로직과 접근 제어 규칙을 생성하는 로직을 분리하여 관리한다.

---

## 6. 인바운드 규칙 구성

### 6.1. 외부 클라이언트 접근 허용

```hcl
resource "aws_vpc_security_group_ingress_rule" "client" {
  for_each          = var.public_alb_client_cidrs
  security_group_id = aws_security_group.tier.public_alb.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.ports.public_alb
  to_port           = var.ports.public_alb
}
```

외부 사용자가 Public ALB에 접근할 수 있도록 인바운드 규칙을 생성한다.

허용할 클라이언트 IP 대역과 포트는 외부에서 전달받는다.

예를 들어 다음과 같은 설정값을 전달하면,

```hcl
public_alb_client_cidrs = ["0.0.0.0/0"]
```

Public ALB의 서비스 포트에 대해 모든 IPv4 주소의 접근을 허용한다.

특정 IP 대역에서만 접근하도록 제한할 수도 있다.

```hcl
public_alb_client_cidrs = [
  "203.0.113.10/32",
  "198.51.100.0/24"
]
```

`for_each`를 사용하므로 지정한 CIDR마다 별도의 인바운드 규칙이 생성된다.

### 6.2. 계층 간 인바운드 규칙 생성

```hcl
resource "aws_vpc_security_group_ingress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.to].id
  referenced_security_group_id = aws_security_group.tier[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}
```

`locals.paths`에 정의된 통신 경로를 반복하여 목적지 Security Group에 인바운드 규칙을 생성한다.

예를 들어 다음 경로를 처리하는 경우,

```hcl
public_to_web = {
  from = "public_alb"
  to   = "web"
}
```

각 설정값은 다음과 같이 결정된다.

| 설정 | 적용되는 값 |
|---|---|
| `security_group_id` | WEB Security Group ID |
| `referenced_security_group_id` | Public ALB Security Group ID |
| `from_port` | WEB 서비스 포트 |
| `to_port` | WEB 서비스 포트 |

결과적으로 WEB Security Group에 다음 규칙이 생성된다.

```text
Public ALB SG ---- TCP 80 ----> WEB SG
```

동일한 방식으로 나머지 계층 간 인바운드 규칙도 자동 생성된다.

---

## 7. 아웃바운드 규칙 구성

### 7.1. 계층 간 아웃바운드 규칙 생성

```hcl
resource "aws_vpc_security_group_egress_rule" "path" {
  for_each                     = local.paths
  security_group_id            = aws_security_group.tier[each.value.from].id
  referenced_security_group_id = aws_security_group.tier[each.value.to].id
  ip_protocol                  = "tcp"
  from_port                    = var.ports[each.value.to]
  to_port                      = var.ports[each.value.to]
}
```

인바운드 규칙과 동일한 `locals.paths`를 사용하지만, 출발지 Security Group에 아웃바운드 규칙을 생성한다.

예를 들어 `public_to_web` 경로의 경우 다음과 같이 구성된다.

| 설정 | 적용되는 값 |
|---|---|
| `security_group_id` | Public ALB Security Group ID |
| `referenced_security_group_id` | WEB Security Group ID |
| `from_port` | WEB 서비스 포트 |
| `to_port` | WEB 서비스 포트 |

### 7.2. 인바운드와 아웃바운드 규칙의 관계

```text
Public ALB SG                          WEB SG
+------------------+              +------------------+
| Outbound         |              | Inbound          |
| 목적지: WEB SG   | -----------> | 출발지: ALB SG   |
| TCP 80           |              | TCP 80           |
+------------------+              +------------------+
```

출발지에서 목적지로 새로운 연결을 시작하려면 출발지의 아웃바운드와 목적지의 인바운드가 모두 허용되어야 한다.

현재 모듈은 하나의 통신 경로를 기반으로 양쪽 규칙을 자동 생성한다.

```text
locals.paths
      |
      +-- ingress_rule.path
      |       목적지의 인바운드 규칙 생성
      |
      +-- egress_rule.path
              출발지의 아웃바운드 규칙 생성
```

따라서 각 계층의 인바운드 및 아웃바운드 규칙을 개별적으로 반복 작성할 필요가 없다.

### 7.3. WEB/WAS 외부 HTTPS 통신 허용

```hcl
resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = toset(["web", "was"])
  security_group_id = aws_security_group.tier[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
```

WEB과 WAS에서 외부 HTTPS 서비스에 접근할 수 있도록 TCP 443 아웃바운드 규칙을 생성한다.

주요 사용 목적은 다음과 같다.

- 운영체제 패키지 다운로드
- 애플리케이션 의존성 다운로드
- 외부 HTTPS API 호출
- AWS Secrets Manager API 호출

실제 인터넷 통신은 Network 모듈에서 구성한 NAT Gateway를 통해 이루어진다.

```text
WEB/WAS EC2
     |
     | Security Group: TCP 443 허용
     v
Private Route Table
     |
     v
NAT Gateway
     |
     v
Internet Gateway
     |
     v
Internet
```

Security Group은 통신을 허용하는 역할을 하고, Route Table과 NAT Gateway는 실제 통신 경로를 제공한다.

현재 구성에서는 외부 HTTP(80) 통신은 허용하지 않으므로 HTTP 기반 패키지 저장소 등을 사용해야 한다면 별도의 규칙이 필요하다.

---

## 8. IP 기반 접근 제어와 Security Group 기반 접근 제어

현재 모듈에서는 두 가지 방식으로 접근을 제어한다.

### 8.1. IP 주소 기반 접근 제어

```hcl
cidr_ipv4 = "0.0.0.0/0"
```

특정 IP 주소 또는 IP 대역을 기준으로 접근을 허용한다.

외부 클라이언트의 Public ALB 접근과 WEB/WAS의 외부 HTTPS 통신에 사용한다.

### 8.2. Security Group 기반 접근 제어

```hcl
referenced_security_group_id = aws_security_group.tier.web.id
```

특정 IP 주소가 아니라 Security Group을 기준으로 접근을 허용한다.

계층 간 내부 통신에 사용하며, 서버의 IP 주소가 변경되거나 서버가 추가되더라도 동일한 Security Group을 사용하면 기존 규칙을 유지할 수 있다.

| 구분 | IP 기반 | Security Group 기반 |
|---|---|---|
| 접근 제어 기준 | IP 주소 및 CIDR | Security Group ID |
| 서버 IP 변경 | 규칙 변경이 필요할 수 있음 | 동일 SG 사용 시 변경 불필요 |
| 서버 추가 | 허용 대역에 따라 규칙 변경 필요 | 동일 SG 사용 시 변경 불필요 |
| 주요 사용 목적 | 외부 네트워크 접근 제어 | AWS 리소스 간 내부 접근 제어 |

Security Group 기반 접근 제어를 사용하면 서버 증설이나 교체 시 접근 제어 정책을 관리하기 편리하다.

---

## 9. 생성된 Security Group 정보 반환

생성된 Security Group ID는 `outputs.tf`를 통해 루트 모듈로 반환한다.

### 9.1. modules/security/outputs.tf 구성 예시

```hcl
output "security_group_ids" {
  value = {
    for tier, sg in aws_security_group.tier :
    tier => sg.id
  }
}
```

반환되는 값의 구조는 다음과 같다.

```hcl
security_group_ids = {
  public_alb   = "sg-xxxxxxxx"
  web          = "sg-xxxxxxxx"
  internal_alb = "sg-xxxxxxxx"
  was          = "sg-xxxxxxxx"
  db           = "sg-xxxxxxxx"
}
```

### 9.2. 다른 모듈에서 Security Group 사용

루트 `main.tf`에서는 반환된 Security Group ID를 각 리소스 생성 모듈에 전달한다.

```hcl
module "web" {
  source = "./modules/compute"

  security_group_id = module.security.security_group_ids.web

  # 나머지 설정 생략
}

module "was" {
  source = "./modules/compute"

  security_group_id = module.security.security_group_ids.was

  # 나머지 설정 생략
}

module "rds" {
  source = "./modules/rds"

  security_group_id = module.security.security_group_ids.db

  # 나머지 설정 생략
}
```

Security 모듈에서는 접근 제어 정책을 생성하고, 각 리소스 생성 모듈에서는 전달받은 Security Group을 실제 리소스에 연결한다.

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
        +-- Network 모듈에서 VPC ID 전달
        |
        +-- 각 계층의 서비스 포트 전달
        |
        +-- 외부 클라이언트 허용 CIDR 전달
        |
        v
modules/security/variables.tf
        |
        v
modules/security/main.tf
        |
        +-- locals.paths : 계층 간 통신 경로 정의
        |
        +-- 계층별 Security Group 5개 생성
        |
        +-- 외부 ALB 인바운드 규칙 생성
        |
        +-- 계층 간 인바운드 규칙 생성
        |
        +-- 계층 간 아웃바운드 규칙 생성
        |
        +-- WEB/WAS HTTPS 아웃바운드 규칙 생성
        |
        v
modules/security/outputs.tf
        |
        | Security Group ID 반환
        v
Root main.tf
        |
        +-- Public ALB 모듈
        +-- WEB Compute 모듈
        +-- Internal ALB 모듈
        +-- WAS Compute 모듈
        +-- RDS 모듈
```

Terraform은 VPC ID, Security Group ID 등의 참조 관계를 기반으로 리소스 간 의존성을 자동으로 파악한다.

---

## 11. 설정 변경 및 확장

### 11.1. 기존 서비스 포트 변경

각 계층의 포트는 외부에서 전달받도록 구성되어 있다.

따라서 루트에서 서비스 포트와 Security Group 포트가 동일한 변수를 참조한다면 `terraform.tfvars`의 설정값 변경만으로 두 설정을 함께 변경할 수 있다.

### 11.2. 새로운 계층 간 통신 경로 추가

예를 들어 WEB에서 WAS로 직접 통신해야 하는 요구사항이 발생하면 `locals.paths`에 다음 경로를 추가할 수 있다.

```hcl
locals {
  paths = {
    public_to_web = { from = "public_alb", to = "web" }
    web_to_alb    = { from = "web", to = "internal_alb" }
    alb_to_was    = { from = "internal_alb", to = "was" }
    was_to_db     = { from = "was", to = "db" }

    web_to_was    = { from = "web", to = "was" }
  }
}
```

기존 반복 생성 로직을 통해 다음 두 가지 규칙이 자동으로 추가된다.

- WEB Security Group의 WAS 방향 아웃바운드 규칙
- WAS Security Group의 WEB 출발지 인바운드 규칙

단, 기존 3-Tier 구조에서는 WEB이 Internal ALB를 통해 WAS에 접근하도록 설계되어 있으므로 실제 요구사항이 없는 경우 직접 통신 경로를 추가하지 않는다.

### 11.3. 현재 모듈의 지원 범위

| 변경 목적 | 수정 대상 |
|---|---|
| 외부 ALB 허용 IP 변경 | `terraform.tfvars` |
| 계층별 서비스 포트 변경 | `terraform.tfvars` |
| 계층 간 통신 경로 추가 | `locals.paths` |
| 새로운 Security Group 추가 | Security 모듈의 `main.tf` |
| 외부 아웃바운드 정책 변경 | Security 모듈의 `main.tf` |
| SSH 접근 허용 | 별도의 인바운드 규칙 추가 |
| HTTP/HTTPS 동시 허용 | 외부 ALB 인바운드 반복 생성 로직 확장 |

현재 모듈은 계층별 단일 서비스 포트를 기준으로 설계되어 있다.

외부 ALB에서 HTTP 80과 HTTPS 443을 동시에 사용하려면 여러 포트를 허용할 수 있도록 입력 변수와 규칙 생성 로직을 확장해야 한다.

또한 SSH 접근, IPv6 접근, 별도의 관리 서버 접근 정책은 현재 구성에 포함되어 있지 않다.

---

## 12. 핵심 정리

- 각 계층에 독립적인 Security Group을 생성한다.
- `locals.paths`에서 허용할 계층 간 통신 경로를 정의한다.
- `for_each`를 사용하여 인바운드 및 아웃바운드 규칙을 반복 생성한다.
- 내부 통신은 IP 주소가 아닌 Security Group ID를 기준으로 허용한다.
- 서비스 포트와 Security Group 포트를 동일한 입력값으로 관리할 수 있다.
- 생성된 Security Group ID는 ALB, Compute, RDS 모듈에 전달한다.
- 기존 규칙 생성 로직을 재사용하여 새로운 통신 경로를 추가할 수 있다.

---

## 13. 참고 공식 문서

- [AWS Security Group](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html)
- [AWS Security Group 규칙](https://docs.aws.amazon.com/vpc/latest/userguide/security-group-rules.html)
- [Terraform aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group)
- [Terraform aws_vpc_security_group_ingress_rule](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule)
- [Terraform aws_vpc_security_group_egress_rule](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule)
