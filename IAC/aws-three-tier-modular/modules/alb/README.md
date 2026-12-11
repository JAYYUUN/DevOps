# AWS ALB 모듈

## 1. 개요

ALB 모듈은 AWS 3-Tier 아키텍처에서 Application Load Balancer를 구성하는 모듈이다.

외부 ALB와 내부 ALB를 별도로 구현하지 않고, 동일한 모듈에 서로 다른 설정값을 전달하여 재사용한다.

루트 모듈에서 Subnet ID, Security Group ID, 리스너 포트, 대상 서버 ID 등을 전달받아 ALB를 생성하고 대상 서버들을 연결한다.

### 주요 기능

- 외부 및 내부 ALB 생성
- Target Group 생성
- HTTP/HTTPS Listener 구성
- HTTPS 사용 시 ACM 인증서 연결
- 대상 서버 Health Check
- EC2 인스턴스의 Target Group 자동 등록
- 생성된 ALB 정보 반환

---

## 2. 디렉터리 구조

```text
modules/alb/
├── main.tf        # ALB, Target Group, Listener 및 대상 서버 등록
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 ALB 정보 반환
└── README.md
```

---

## 3. 전체 ALB 구성

```text
Internet
    |
    | HTTPS 443
    v
Public ALB
    |
    +-- Listener (HTTPS 443)
    |
    +-- Target Group (HTTP 80)
            |
            +-- WEB EC2 (AZ-A)
            +-- WEB EC2 (AZ-C)
                    |
                    | HTTP 80
                    v
              Internal ALB
                    |
                    +-- Listener (HTTP 80)
                    |
                    +-- Target Group (HTTP 8080)
                            |
                            +-- WAS EC2 (AZ-A)
                            +-- WAS EC2 (AZ-C)
                                    |
                                    | TCP 3306
                                    v
                                   RDS
```

외부 ALB는 외부 사용자의 요청을 WEB 서버로 분산하고, 내부 ALB는 WEB 서버에서 전달받은 요청을 WAS 서버로 분산한다.

두 ALB는 동일한 모듈을 사용하지만 배치되는 Subnet, Security Group, Listener, Target Group 및 대상 서버가 서로 다르다.

---

## 4. 주요 입력 설정값

| 입력 변수 | 설명 |
|---|---|
| `name` | ALB 이름 |
| `internal` | 외부 또는 내부 ALB 구성 여부 |
| `vpc_id` | Target Group이 속할 VPC ID |
| `subnet_ids` | ALB가 배치될 Subnet ID |
| `security_group_id` | ALB에 적용할 Security Group ID |
| `listener_port` | ALB가 요청을 수신할 포트 |
| `listener_protocol` | ALB가 요청을 수신할 프로토콜 |
| `certificate_arn` | HTTPS에 사용할 ACM 인증서 ARN |
| `target_port` | 대상 서버로 요청을 전달할 포트 |
| `target_ids` | Target Group에 등록할 EC2 인스턴스 ID |
| `health_check_path` | 대상 서버의 정상 상태를 확인할 경로 |

---

## 5. ALB 리소스 생성 과정

### 5.1. Application Load Balancer 생성

```hcl
resource "aws_lb" "this" {
  name               = var.name
  internal           = var.internal
  load_balancer_type = "application"
  security_groups    = [var.security_group_id]
  subnets            = var.subnet_ids
}
```

`aws_lb`는 실제 Application Load Balancer를 생성하는 리소스이다.

`internal` 설정에 따라 외부 ALB 또는 내부 ALB로 생성된다.

| 설정값 | 동작 |
|---|---|
| `internal = false` | Internet-facing ALB 생성 |
| `internal = true` | Internal ALB 생성 |

Network 모듈에서 생성한 Subnet ID와 Security 모듈에서 생성한 Security Group ID를 전달받아 ALB의 네트워크 환경을 구성한다.

현재 모듈은 `load_balancer_type`을 `application`으로 고정하므로 NLB는 생성하지 않는다.

### 5.2. Target Group 생성

```hcl
resource "aws_lb_target_group" "this" {
  name_prefix = var.internal ? "was-" : "web-"
  port        = var.target_port
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = var.vpc_id
}
```

Target Group은 ALB가 요청을 전달할 대상 서버들을 묶어 관리하는 리소스이다.

| 설정 | 설명 |
|---|---|
| `name_prefix` | 내부 ALB는 was-, 외부 ALB는 web- 사용 |
| `port` | 대상 서버의 서비스 포트 |
| `protocol` | 대상 서버와 통신할 프로토콜 |
| `target_type` | EC2 인스턴스 ID를 기준으로 대상 등록 |
| `vpc_id` | 대상 서버가 속한 VPC |

현재 모듈에서는 ALB와 대상 서버 간 통신 프로토콜을 HTTP로 고정한다.

따라서 외부 ALB에서 HTTPS 요청을 수신하더라도 WEB 서버에는 HTTP로 전달할 수 있다.

### 5.3. Health Check 설정

```hcl
health_check {
  path    = var.health_check_path
  matcher = "200"
}
```

ALB는 Target Group에 등록된 서버가 정상적으로 서비스를 제공하는지 주기적으로 확인한다.

예를 들어 다음 설정값을 전달하면,

```hcl
health_check_path = "/health"
```

ALB는 대상 서버의 서비스 포트로 `/health` 경로에 요청을 보내고 HTTP 200 응답을 기준으로 정상 상태를 판단한다.

```text
ALB
 |
 +-- WEB-01:80/health ---- HTTP 200 --> Healthy
 |
 +-- WEB-02:80/health ---- 응답 실패 --> Unhealthy
```

일반적으로 정상 상태인 대상 서버에 요청을 분산한다.

단, 모든 등록 대상이 비정상 상태이면 ALB의 Fail-open 동작에 의해 비정상 대상에도 요청이 전달될 수 있다.

Health Check 경로와 실제 애플리케이션에서 제공하는 경로가 일치해야 한다.

### 5.4. Target Group 교체 정책

```hcl
lifecycle {
  create_before_destroy = true
}
```

Target Group의 재생성이 필요한 설정을 변경할 경우 기존 Target Group을 먼저 삭제하지 않고 새로운 Target Group을 먼저 생성하도록 설정한다.

```text
새로운 Target Group 생성
          |
          v
Listener 및 대상 서버 연결 변경
          |
          v
기존 Target Group 삭제
```

리소스 교체 과정에서 발생할 수 있는 서비스 중단을 줄이기 위한 설정이다.

다만 이 설정만으로 무중단 교체가 보장되는 것은 아니다.

### 5.5. Listener 생성

```hcl
resource "aws_lb_listener" "this" {
  load_balancer_arn = aws_lb.this.arn
  port              = var.listener_port
  protocol          = var.listener_protocol
  certificate_arn   = var.listener_protocol == "HTTPS" ? var.certificate_arn : null

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}
```

Listener는 ALB에서 어떤 포트와 프로토콜로 요청을 수신하고, 수신한 요청을 어디로 전달할지 결정한다.

| 설정 | 설명 |
|---|---|
| `load_balancer_arn` | Listener를 연결할 ALB |
| `port` | 요청을 수신할 포트 |
| `protocol` | HTTP 또는 HTTPS |
| `certificate_arn` | HTTPS 사용 시 연결할 ACM 인증서 |
| `default_action` | 수신한 요청의 기본 처리 방식 |
| `target_group_arn` | 요청을 전달할 Target Group |

Listener 포트와 Target Group 포트는 서로 다르게 설정할 수 있다.

```text
Public ALB Listener : HTTPS 443
           |
           v
Target Group        : HTTP 80
           |
           v
WEB EC2             : HTTP 80
```

### 5.6. Target Group에 EC2 등록

```hcl
resource "aws_lb_target_group_attachment" "this" {
  for_each         = var.target_ids
  target_group_arn = aws_lb_target_group.this.arn
  target_id        = each.value
}
```

Compute 모듈에서 생성한 EC2 인스턴스 ID를 전달받아 Target Group에 등록한다.

`for_each`를 사용하므로 서버마다 별도의 등록 코드를 작성할 필요가 없다.

예를 들어 다음과 같은 인스턴스 ID를 전달받으면,

```hcl
target_ids = {
  "web-01" = "i-xxxxxxxx"
  "web-02" = "i-yyyyyyyy"
}
```

다음과 같이 두 개의 EC2 인스턴스를 등록한다.

```text
Target Group
    |
    +-- WEB-01 (i-xxxxxxxx)
    +-- WEB-02 (i-yyyyyyyy)
```

서버를 증설하면 전달받는 `target_ids`가 증가하고, 추가된 서버도 Target Group에 등록된다.

Terraform에서 `for_each`를 사용하려면 각 항목의 키가 plan 단계에서 확정되어 있어야 한다.

따라서 EC2 ID 자체를 키로 사용하기보다는 서버 이름 등 미리 결정된 키와 EC2 ID를 조합한 Map 형태로 전달하는 것이 적절하다.

---

## 6. 외부 ALB와 내부 ALB 구성

### 6.1. 외부 ALB

외부 사용자의 요청을 수신하고 WEB 서버로 전달한다.

```text
Internet
    |
    | HTTPS 443
    v
Public ALB
    |
    | HTTP 80
    v
WEB EC2
```

주요 설정 예시는 다음과 같다.

```hcl
internal          = false
listener_port     = 443
listener_protocol = "HTTPS"
target_port       = 80
health_check_path = "/health"
```

Public Subnet에 배치하며, 외부 ALB용 Security Group을 연결한다.

### 6.2. 내부 ALB

WEB 서버에서 전달받은 요청을 WAS 서버로 분산한다.

```text
WEB EC2
    |
    | HTTP 80
    v
Internal ALB
    |
    | HTTP 8080
    v
WAS EC2
```

주요 설정 예시는 다음과 같다.

```hcl
internal          = true
listener_port     = 80
listener_protocol = "HTTP"
target_port       = 8080
health_check_path = "/health"
```

Private Subnet에 배치하며, 내부 ALB용 Security Group을 연결한다.

### 6.3. 구성 방식 비교

| 구분 | Public ALB | Internal ALB |
|---|---|---|
| internal | false | true |
| 배치 영역 | Public Subnet | Private Subnet |
| 접근 주체 | 외부 사용자 | WEB 서버 |
| Listener 포트 | 443 | 80 |
| Listener 프로토콜 | HTTPS | HTTP |
| Target 포트 | 80 | 8080 |
| Target 서버 | WEB EC2 | WAS EC2 |
| ACM 인증서 | 사용 | 미사용 |

위 포트 및 프로토콜은 구성 예시이며 실제 값은 루트 모듈에서 전달받는다.

동일한 ALB 모듈을 두 번 호출하여 서로 다른 역할의 ALB를 생성할 수 있다.

---

## 7. HTTPS 및 ACM 인증서 연동

```hcl
certificate_arn = var.listener_protocol == "HTTPS" ? var.certificate_arn : null
```

Listener 프로토콜이 HTTPS인 경우에만 전달받은 ACM 인증서를 연결한다.

HTTP인 경우에는 인증서를 연결하지 않는다.

루트 `terraform.tfvars`의 설정 예시는 다음과 같다.

```hcl
public_alb = {
  listener_port     = 443
  listener_protocol = "HTTPS"
  health_check_path = "/health"
  certificate_arn   = "arn:aws:acm:ap-northeast-2:123456789012:certificate/xxxx"
}
```

기존에 발급받은 ACM 인증서 ARN을 전달하면 해당 인증서를 ALB에 연결할 수 있다.

```text
Client
   |
   | HTTPS (암호화)
   v
Public ALB
   |
   | ACM 인증서를 이용한 TLS 종료
   |
   | HTTP (평문)
   v
WEB EC2
```

현재 모듈에서는 ALB와 대상 서버 간 프로토콜을 HTTP로 고정하므로 TLS 암호화는 ALB에서 종료된다.

HTTPS를 사용하려면 외부 ALB의 Security Group에서도 TCP 443 인바운드를 허용해야 한다.

---

## 8. 다른 모듈과의 연결

ALB 모듈은 Network, Security, Compute 모듈에서 생성한 리소스 정보를 전달받는다.

```text
Network 모듈
    |
    +-- VPC ID
    +-- Subnet ID
            |
            v
        ALB 모듈 <------ Security Group ID ------ Security 모듈
            ^
            |
            +------------ EC2 Instance ID ------- Compute 모듈
```

| 모듈 | 전달하는 정보 |
|---|---|
| Network | VPC ID, Subnet ID |
| Security | ALB에 적용할 Security Group ID |
| Compute | Target Group에 등록할 EC2 인스턴스 ID |

ALB 모듈은 네트워크, 보안 정책, 대상 서버를 직접 생성하지 않고 각 모듈에서 생성한 리소스를 전달받아 연결한다.

---

## 9. 생성된 ALB 정보 반환

생성된 ALB 정보는 `outputs.tf`를 통해 루트 모듈로 반환할 수 있다.

### 9.1. 주요 반환값

```hcl
output "arn" {
  value = aws_lb.this.arn
}

output "dns_name" {
  value = aws_lb.this.dns_name
}

output "zone_id" {
  value = aws_lb.this.zone_id
}
```

| 반환값 | 사용 목적 |
|---|---|
| `arn` | WAF 등의 외부 리소스와 ALB 연결 |
| `dns_name` | ALB 접속 주소 및 WEB의 프록시 설정 |
| `zone_id` | Route 53 Alias 레코드 구성 |

### 9.2. 내부 ALB 주소 사용

루트 `main.tf`에서 내부 ALB의 DNS 주소를 WEB 서버의 초기 구성 스크립트에 전달한다.

```hcl
user_data = templatefile("${path.module}/templates/web.sh.tftpl", {
  upstream_host = module.internal_alb.dns_name
  upstream_port = var.internal_alb.listener_port

  # 나머지 설정 생략
})
```

WEB 서버는 전달받은 내부 ALB 주소를 Nginx의 Upstream 대상으로 사용할 수 있다.

### 9.3. Route 53 및 WAF 연동

외부 ALB의 반환값은 별도로 구성한 Route 53 및 WAF 리소스에서도 사용할 수 있다.

```hcl
# Route 53 Alias 레코드에서 사용
module.public_alb.dns_name
module.public_alb.zone_id

# WAF Association에서 사용
module.public_alb.arn
```

Route 53과 WAF는 현재 ALB 모듈에서 직접 생성하지 않고 별도의 리소스 또는 모듈에서 구성한다.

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
        +-- Network 모듈에서 VPC ID, Subnet ID 전달
        |
        +-- Security 모듈에서 Security Group ID 전달
        |
        +-- Compute 모듈에서 EC2 Instance ID 전달
        |
        +-- Listener 및 Target Group 설정값 전달
        |
        v
modules/alb/variables.tf
        |
        v
modules/alb/main.tf
        |
        +-- Application Load Balancer 생성
        |
        +-- Target Group 생성
        |       |
        |       +-- Health Check 설정
        |
        +-- Listener 생성 및 Target Group 연결
        |
        +-- EC2 인스턴스를 Target Group에 등록
        |
        v
modules/alb/outputs.tf
        |
        | ALB ARN, DNS Name, Zone ID 반환
        v
Root main.tf
        |
        +-- WEB 서버의 Nginx 설정
        +-- Route 53 연동
        +-- WAF 연동
```

위 흐름은 리소스 간 연결 관계를 설명하기 위한 것이다.

Terraform은 코드가 작성된 순서가 아니라 리소스 간 참조 관계를 기반으로 생성 순서를 결정한다.

---

## 11. 설정 변경 및 확장

| 변경 목적 | 수정 대상 |
|---|---|
| Listener 포트 변경 | `terraform.tfvars` |
| HTTP/HTTPS 변경 | `terraform.tfvars` |
| ACM 인증서 변경 | `terraform.tfvars` |
| Target 서버 서비스 포트 변경 | `terraform.tfvars` |
| Health Check 경로 변경 | `terraform.tfvars` |
| Target 서버 증설 | Compute 모듈의 입력 설정값 |
| HTTP → HTTPS 리다이렉트 추가 | ALB 모듈의 `main.tf` |
| URL 경로 기반 라우팅 추가 | ALB 모듈의 `main.tf` |
| Target Group HTTPS 통신 추가 | ALB 모듈의 `main.tf` |
| WAF 연결 | 별도의 WAF 모듈 |
| 도메인 연결 | 루트 `route53.tf` |
| ALB 접근 제어 변경 | Security 모듈 |

현재 ALB 모듈은 ALB당 하나의 Listener와 하나의 Target Group을 생성하도록 설계되어 있다.

따라서 다음 기능은 별도의 리소스 또는 생성 로직을 추가해야 한다.

- HTTP 80과 HTTPS 443 Listener 동시 구성
- HTTP 요청을 HTTPS로 리다이렉트
- URL 경로 또는 도메인 기반 라우팅
- 여러 Target Group으로 요청 분산
- ALB Access Log의 S3 저장

또한 ALB에는 Elastic IP를 직접 할당할 수 없다.

---

## 12. 핵심 정리

- 동일한 ALB 모듈을 재사용하여 외부 ALB와 내부 ALB를 생성한다.
- Listener는 요청을 수신할 포트와 프로토콜을 결정한다.
- Target Group은 요청을 전달할 대상 서버들을 관리한다.
- Health Check를 통해 대상 서버의 정상 상태를 확인한다.
- Compute 모듈에서 생성한 EC2 인스턴스를 Target Group에 자동 등록한다.
- HTTPS Listener 사용 시 ACM 인증서를 연결한다.
- 생성된 ALB 정보를 WEB, Route 53, WAF 구성에서 재사용할 수 있다.

---

## 13. 참고 공식 문서

- [AWS Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/introduction.html)
- [ALB Listener](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-listeners.html)
- [ALB Target Group](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-target-groups.html)
- [ALB Health Check](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)
- [Terraform aws_lb](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb)
- [Terraform aws_lb_listener](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_listener)
- [Terraform aws_lb_target_group](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group)
- [Terraform aws_lb_target_group_attachment](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/lb_target_group_attachment)
