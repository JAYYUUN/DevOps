# AWS WAF 모듈

## 1. 개요

WAF 모듈은 AWS 3-Tier 아키텍처에서 외부 ALB로 들어오는 웹 요청을 검사하고 악성 요청을 차단하기 위한 모듈이다.

AWS에서 제공하는 Managed Rule Group을 사용하여 일반적인 웹 애플리케이션 공격, 알려진 악성 요청 패턴, SQL Injection 공격 등을 방어한다.

WAF는 ALB 모듈과 분리하여 구성하며, 루트 모듈에서 외부 ALB의 ARN을 전달받아 연결한다.

### 주요 기능

- WAF Web ACL 생성
- AWS Managed Rule Group 적용
- 일반적인 웹 애플리케이션 공격 방어
- SQL Injection 공격 방어
- 알려진 악성 요청 패턴 차단
- CloudWatch를 통한 보안 지표 모니터링
- 외부 ALB와 WAF 연결

---

## 2. 디렉터리 구조

```text
modules/waf/
├── main.tf        # WAF Web ACL, 보안 규칙 및 ALB 연결
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 WAF 정보 반환
└── README.md
```

---

## 3. 전체 보안 구성

```text
Internet
    |
    | HTTPS 443
    v
Public ALB
    |
    +-- AWS WAF Web ACL
    |       |
    |       +-- 일반적인 웹 공격 검사
    |       +-- 알려진 악성 요청 검사
    |       +-- SQL Injection 검사
    |       |
    |       +-- 악성 요청 : 차단
    |       +-- 정상 요청 : 허용
    |
    v
WEB EC2
    |
    v
Internal ALB
    |
    v
WAS EC2
    |
    v
RDS
```

WAF는 외부 ALB에 연결되어 HTTP/HTTPS 요청의 내용을 검사한다.

보안 규칙에 의해 차단된 요청은 WEB 서버로 전달되지 않으며, 허용된 요청은 기존 ALB의 Listener 및 Target Group 설정에 따라 전달된다.

WAF는 별도의 서버나 네트워크 장비를 배치하는 방식이 아니라, AWS 리소스에 Web ACL을 연결하여 사용하는 관리형 보안 서비스이다.

---

## 4. 주요 입력 설정값

| 입력 변수 | 설명 |
|---|---|
| `name` | 생성할 WAF Web ACL 이름 |
| `resource_arn` | WAF를 연결할 AWS 리소스의 ARN |

현재 모듈에서는 WAF 이름과 연결 대상만 외부에서 전달받는다.

보안 규칙의 종류, 검사 순서, 기본 처리 방식, 모니터링 설정은 모듈 내부에서 공통 설정으로 관리한다.

---

## 5. WAF 리소스 생성 과정

### 5.1. Web ACL 생성

```hcl
resource "aws_wafv2_web_acl" "this" {
  name  = var.name
  scope = "REGIONAL"

  default_action {
    allow {}
  }
}
```

Web ACL은 웹 요청을 검사할 보안 규칙들을 묶어 관리하는 리소스이다.

| 설정 | 설명 |
|---|---|
| `name` | Web ACL 이름 |
| `scope` | WAF가 적용될 리소스의 범위 |
| `default_action` | 보안 규칙에서 최종 처리되지 않은 요청의 기본 동작 |

AWS WAF의 scope는 다음과 같이 구분된다.

| Scope | 적용 대상 예시 |
|---|---|
| `REGIONAL` | ALB, API Gateway 등의 리전 기반 서비스 |
| `CLOUDFRONT` | CloudFront |

현재 모듈은 ALB에 연결하기 위해 `REGIONAL`로 고정한다.

### 5.2. 기본 요청 처리 방식

```hcl
default_action {
  allow {}
}
```

보안 규칙을 평가한 결과 요청을 차단하거나 허용하는 등의 최종 동작이 결정되지 않았다면 기본적으로 요청을 허용한다.

```text
웹 요청 수신
     |
     v
WAF 보안 규칙 검사
     |
     +-- 차단 규칙에 해당 --> Block
     |
     +-- 최종 동작 없음 ----> Allow
```

현재 모듈은 기본적으로 요청을 허용하되, 관리형 보안 규칙에 의해 악성으로 판단된 요청을 차단하는 방식이다.

---

## 6. AWS Managed Rule Group 구성

AWS Managed Rule Group은 AWS에서 관리하는 사전 정의된 웹 보안 규칙 집합이다.

사용자가 공격 패턴과 탐지 조건을 직접 작성하지 않아도 AWS에서 제공하는 보안 규칙을 적용할 수 있다.

현재 모듈에서는 다음 3개의 Managed Rule Group을 사용한다.

| 규칙 그룹 | 우선순위 | 주요 역할 |
|---|---:|---|
| AWSManagedRulesCommonRuleSet | 1 | 일반적인 웹 애플리케이션 공격 방어 |
| AWSManagedRulesKnownBadInputsRuleSet | 2 | 알려진 악성 요청 패턴 검사 |
| AWSManagedRulesSQLiRuleSet | 3 | SQL Injection 공격 방어 |

### 6.1. Common Rule Set

```hcl
statement {
  managed_rule_group_statement {
    name        = "AWSManagedRulesCommonRuleSet"
    vendor_name = "AWS"
  }
}
```

일반적인 웹 애플리케이션 공격을 탐지하기 위한 기본 보안 규칙 그룹이다.

주요 검사 대상은 다음과 같다.

- Cross-Site Scripting(XSS)
- Local File Inclusion(LFI)
- Remote File Inclusion(RFI)
- 비정상적인 HTTP 요청
- 요청 헤더, URI, Body 등의 크기 제한

일반적인 웹 서비스에 적용할 수 있는 기본적인 웹 보안 정책이다.

### 6.2. Known Bad Inputs Rule Set

```hcl
statement {
  managed_rule_group_statement {
    name        = "AWSManagedRulesKnownBadInputsRuleSet"
    vendor_name = "AWS"
  }
}
```

알려진 악성 입력 패턴과 취약점 악용에 사용되는 요청을 탐지하는 규칙 그룹이다.

기존에 알려진 공격 패턴이 포함된 HTTP 요청을 검사하여 해당 규칙의 동작에 따라 차단한다.

### 6.3. SQL Injection Rule Set

```hcl
statement {
  managed_rule_group_statement {
    name        = "AWSManagedRulesSQLiRuleSet"
    vendor_name = "AWS"
  }
}
```

HTTP 요청에 포함된 SQL Injection 공격 패턴을 탐지하는 규칙 그룹이다.

주로 다음과 같은 요청 영역을 검사한다.

- Query String
- Request Body
- URI Path
- Cookie

악성 SQL 구문이 포함된 요청을 탐지하여 애플리케이션 및 데이터베이스에 대한 공격 위험을 줄인다.

단, WAF만으로 모든 SQL Injection 공격을 방어할 수 있는 것은 아니므로 애플리케이션에서도 Prepared Statement 등의 보안 처리가 필요하다.

---

## 7. 보안 규칙 평가 순서 및 동작

### 7.1. 규칙 우선순위

```hcl
priority = 1
```

WAF는 priority 값이 낮은 규칙부터 평가한다.

현재 모듈의 규칙 평가 순서는 다음과 같다.

```text
HTTP/HTTPS 요청
      |
      v
CommonRuleSet (priority 1)
      |
      v
KnownBadInputsRuleSet (priority 2)
      |
      v
SQLiRuleSet (priority 3)
      |
      v
Default Action : Allow
```

평가 과정에서 Block 등의 종료 동작이 결정되면 이후 규칙은 평가하지 않는다.

### 7.2. Managed Rule Group 동작 방식

```hcl
override_action {
  none {}
}
```

AWS Managed Rule Group에 정의된 기본 동작을 그대로 사용하도록 설정한다.

| 설정 | 설명 |
|---|---|
| `none {}` | 관리형 규칙에 정의된 동작을 그대로 사용 |
| `count {}` | 규칙 그룹의 결과를 Count로 처리하여 모니터링 |

현재 모듈에서는 `none`을 사용하므로 관리형 규칙에서 Block으로 정의된 요청은 실제로 차단될 수 있다.

운영 중인 서비스에 처음 WAF를 적용하는 경우 정상 요청이 차단되는 오탐(False Positive)이 발생할 수 있다.

따라서 초기에는 Count 방식으로 탐지 결과를 확인한 후 차단 정책을 적용하는 방법도 사용할 수 있다.

---

## 8. CloudWatch 모니터링 설정

```hcl
visibility_config {
  cloudwatch_metrics_enabled = true
  metric_name                = var.name
  sampled_requests_enabled   = true
}
```

WAF 전체 및 개별 보안 규칙에 대한 모니터링 기능을 활성화한다.

| 설정 | 설명 |
|---|---|
| `cloudwatch_metrics_enabled` | CloudWatch 지표 수집 활성화 |
| `metric_name` | CloudWatch에서 사용할 지표 이름 |
| `sampled_requests_enabled` | 검사된 요청의 일부 샘플 조회 활성화 |

CloudWatch를 통해 다음과 같은 정보를 확인할 수 있다.

- 허용된 요청 수(AllowedRequests)
- 차단된 요청 수(BlockedRequests)
- Count 처리된 요청 수(CountedRequests)
- 보안 규칙별 탐지 및 차단 현황

현재 모듈은 Web ACL 전체뿐만 아니라 각 Managed Rule Group에도 개별 모니터링 설정을 적용한다.

### 8.1. 모니터링과 로그 저장의 차이

현재 구성에서는 CloudWatch Metrics와 Sampled Requests를 활성화하지만, 전체 WAF 요청 로그를 별도로 저장하지는 않는다.

| 구분 | 현재 지원 여부 |
|---|---|
| CloudWatch Metrics | O |
| Sampled Requests | O |
| 전체 WAF 요청 로그 저장 | X |

전체 WAF 로그를 저장하려면 다음 Terraform 리소스를 추가해야 한다.

```hcl
aws_wafv2_web_acl_logging_configuration
```

로그 저장 대상으로 CloudWatch Logs, S3 또는 Amazon Data Firehose를 사용할 수 있다.

---

## 9. WAF와 ALB 연결

```hcl
resource "aws_wafv2_web_acl_association" "this" {
  resource_arn = var.resource_arn
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}
```

Web ACL을 생성하는 것만으로는 ALB의 요청을 검사하지 않는다.

Web ACL Association을 생성하여 실제 보호 대상인 ALB에 연결해야 한다.

| 설정 | 설명 |
|---|---|
| `resource_arn` | 보호 대상인 ALB의 ARN |
| `web_acl_arn` | 생성한 WAF Web ACL의 ARN |

```text
ALB 모듈
    |
    | ALB ARN 반환
    v
Root main.tf
    |
    | resource_arn 전달
    v
WAF 모듈
    |
    +-- Web ACL 생성
    |
    +-- Web ACL Association 생성
              |
              v
         Public ALB에 연결
```

AWS 콘솔에서 ALB에 WAF를 연결하는 것과 동일한 연결 관계를 Terraform에서는 별도의 Association 리소스로 구성한다.

---

## 10. 루트 모듈에서 WAF 사용

### 10.1. 루트 terraform.tfvars

```hcl
waf = {
  enabled = true
}
```

WAF 생성 여부를 외부 설정값으로 관리한다.

### 10.2. 루트 variables.tf

```hcl
variable "waf" {
  type = object({
    enabled = optional(bool, false)
  })

  default = {}
}
```

WAF 활성화 여부를 입력받으며, 별도로 지정하지 않으면 비활성화한다.

### 10.3. 루트 main.tf

```hcl
module "waf" {
  source = "./modules/waf"

  count = var.waf.enabled ? 1 : 0

  name         = "${var.project_name}-waf"
  resource_arn = module.public_alb.arn
}
```

| 설정 | 설명 |
|---|---|
| `source` | WAF 모듈 경로 |
| `count` | WAF 모듈 생성 여부 |
| `name` | WAF 이름 |
| `resource_arn` | 외부 ALB 모듈에서 반환한 ARN |

`waf.enabled` 설정에 따라 다음과 같이 동작한다.

| 설정값 | 동작 |
|---|---|
| `true` | WAF 생성 및 외부 ALB 연결 |
| `false` | WAF를 생성하지 않음 |

기존에 생성된 WAF를 false로 변경하면 Terraform은 해당 WAF 및 연결 리소스를 삭제 대상으로 처리한다.

### 10.4. ALB 모듈의 outputs.tf

WAF 모듈에 ALB의 ARN을 전달하려면 ALB 모듈에서 ARN을 반환해야 한다.

```hcl
output "arn" {
  value = aws_lb.this.arn
}
```

루트 main.tf에서는 반환된 값을 다음과 같이 참조한다.

```hcl
resource_arn = module.public_alb.arn
```

WAF 모듈은 ALB를 직접 생성하거나 조회하지 않고, 루트 모듈에서 전달받은 ARN을 사용하여 연결한다.

---

## 11. WAF와 Security Group의 차이

WAF와 Security Group은 서로 다른 영역에서 접근을 제어한다.

| 구분 | Security Group | WAF |
|---|---|---|
| 제어 계층 | L3/L4 | L7 |
| 검사 대상 | IP, 포트, 프로토콜 | HTTP/HTTPS 요청 내용 |
| IP 기반 접근 제어 | O | O |
| 포트 기반 접근 제어 | O | X |
| SQL Injection 탐지 | X | O |
| XSS 공격 탐지 | X | O |
| 적용 대상 | EC2, ALB, RDS 등 | ALB, CloudFront 등 지원 서비스 |

```text
외부 사용자
      |
      v
Security Group
IP 및 TCP 443 접근 허용 여부 확인
      |
      v
Public ALB + WAF
HTTP/HTTPS 요청 내용 검사
      |
      v
WEB 서버
```

Security Group에서 HTTPS 접근을 허용하더라도 해당 요청에 악성 웹 공격 패턴이 포함되어 있다면 WAF에서 차단할 수 있다.

WAF는 Security Group을 대체하는 것이 아니라 웹 애플리케이션 계층의 보안을 추가하는 역할을 한다.

---

## 12. 생성된 WAF 정보 반환

생성된 WAF 정보는 outputs.tf를 통해 루트 모듈로 반환할 수 있다.

```hcl
output "id" {
  value = aws_wafv2_web_acl.this.id
}

output "arn" {
  value = aws_wafv2_web_acl.this.arn
}

output "name" {
  value = aws_wafv2_web_acl.this.name
}
```

| 반환값 | 사용 목적 |
|---|---|
| `id` | WAF Web ACL 식별 |
| `arn` | 로그 설정 및 다른 리소스 연결 |
| `name` | 생성된 WAF 이름 확인 |

루트에서 count를 사용하여 WAF 모듈을 생성하므로 반환값을 참조할 때는 인덱스를 사용해야 한다.

```hcl
module.waf[0].arn
```

단, WAF가 활성화되어 실제 모듈 인스턴스가 존재하는 경우에만 참조할 수 있다.

---

## 13. 전체 리소스 생성 및 연결 흐름

```text
terraform.tfvars
        |
        | waf.enabled 설정
        v
Root variables.tf
        |
        v
Root main.tf
        |
        +-- WAF 생성 여부 결정
        |
        +-- WAF 이름 전달
        |
        +-- Public ALB 모듈의 ARN 전달
        |
        v
modules/waf/variables.tf
        |
        v
modules/waf/main.tf
        |
        +-- Web ACL 생성
        |
        +-- Common Rule Set 적용
        |
        +-- Known Bad Inputs Rule Set 적용
        |
        +-- SQL Injection Rule Set 적용
        |
        +-- CloudWatch 모니터링 설정
        |
        +-- Web ACL Association 생성
        |
        v
Public ALB에 WAF 연결
        |
        v
modules/waf/outputs.tf
```

Terraform은 ALB ARN과 Web ACL ARN의 참조 관계를 기반으로 리소스 간 의존성을 자동으로 파악한다.

따라서 ALB와 Web ACL이 생성된 이후 Association 리소스가 생성된다.

---

## 14. 설정 변경 및 확장

현재 WAF 모듈은 3개의 AWS Managed Rule Group을 공통 보안 정책으로 적용하도록 설계되어 있다.

| 변경 목적 | 수정 대상 |
|---|---|
| WAF 활성화 및 비활성화 | 루트 terraform.tfvars |
| WAF 연결 대상 변경 | 루트 main.tf |
| Managed Rule Group 추가 | WAF 모듈의 main.tf |
| 보안 규칙 우선순위 변경 | WAF 모듈의 main.tf |
| Count 또는 차단 정책 변경 | WAF 모듈의 main.tf |
| 특정 IP 허용 및 차단 | IP Set 및 Rule 추가 |
| 국가별 접근 제한 | Geo Match Rule 추가 |
| 과도한 요청 제한 | Rate-based Rule 추가 |
| 전체 WAF 로그 저장 | Logging Configuration 추가 |

현재 모듈에는 다음 기능이 별도로 구성되어 있지 않다.

- IP 기반 허용 및 차단 목록
- 국가별 접근 제한
- Rate Limiting
- Bot Control
- 사용자 정의 보안 규칙
- 전체 WAF 요청 로그 저장

보안 요구사항에 따라 WAF 모듈에 필요한 규칙과 리소스를 추가하여 확장할 수 있다.

또한 WAF는 Web ACL, 규칙, 처리 요청 수 등에 따라 별도 비용이 발생하므로 운영 환경에서는 적용할 규칙과 예상 트래픽을 고려해야 한다.

---

## 15. 핵심 정리

- WAF 모듈은 외부 ALB에 웹 애플리케이션 보안 정책을 적용한다.
- Web ACL은 웹 요청을 검사할 보안 규칙들을 관리한다.
- AWS Managed Rule Group을 사용하여 공격 패턴을 직접 작성하지 않고 보안 정책을 적용한다.
- priority를 통해 보안 규칙의 평가 순서를 결정한다.
- Web ACL Association을 통해 생성된 WAF를 ALB에 연결한다.
- CloudWatch Metrics를 통해 탐지 및 차단 현황을 확인한다.
- Security Group은 네트워크 접근을 제어하고, WAF는 웹 요청의 내용을 검사한다.
- ALB와 WAF를 별도의 모듈로 분리하여 독립적으로 관리하고 확장할 수 있다.

---

## 16. 참고 공식 문서

- [AWS WAF 개요](https://docs.aws.amazon.com/waf/latest/developerguide/what-is-aws-waf.html)
- [AWS WAF Web ACL](https://docs.aws.amazon.com/waf/latest/developerguide/web-acl.html)
- [AWS Managed Rule Groups](https://docs.aws.amazon.com/waf/latest/developerguide/aws-managed-rule-groups.html)
- [AWS WAF 리소스 연결](https://docs.aws.amazon.com/waf/latest/developerguide/web-acl-associating-aws-resource.html)
- [AWS WAF 로깅](https://docs.aws.amazon.com/waf/latest/developerguide/logging.html)
- [Terraform aws_wafv2_web_acl](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl)
- [Terraform aws_wafv2_web_acl_association](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_association)
- [Terraform aws_wafv2_web_acl_logging_configuration](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/wafv2_web_acl_logging_configuration)
