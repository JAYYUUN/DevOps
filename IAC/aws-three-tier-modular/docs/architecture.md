# AWS 3-Tier 아키텍처

WAS가 부팅할 때 필요한 설정과 각 AWS 리소스의 입력값, 출력값 및 의존성을 설명한다.

## 목차

- [1. WAS 모듈에 전달하는 전체 설정의 의미](#1-was-모듈에-전달하는-전체-설정의-의미)
- [2. 전체 3-Tier 인프라가 구성되는 과정](#2-전체-3-tier-인프라가-구성되는-과정)

## 1. WAS 모듈에 전달하는 전체 설정의 의미

실제 프로젝트의 WAS 모듈에는 사용자가 입력한 값뿐만 아니라 다른 모듈의 반환값, AWS에서 조회한 데이터, 부팅 스크립트 등이 함께 전달된다.

```hcl
module "was" {
  source = "./modules/compute"

  name                 = "${var.project_name}-was"
  subnets_by_az        = module.network.subnet_ids.was
  security_group_id    = module.security.security_group_ids.was
  ami_id               = var.was.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.was.ami_id
  instance_type        = var.was.instance_type
  instances_per_az     = var.was.instances_per_az
  root_volume_size_gib = var.was.root_volume_size_gib
  iam_instance_profile = aws_iam_instance_profile.was.name

  user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
    region      = var.aws_region
    listen_port = var.was.service_port
    health_path = var.internal_alb.health_check_path
    db_host     = module.rds.host
    db_port     = var.rds.port
    db_name     = var.rds.db_name
    secret_arn  = module.rds.secret_arn
    app         = file("${path.module}/templates/app.py")
  })

  depends_on = [
    module.network,
    module.security,
    aws_iam_role_policy.was_secret
  ]
}
```

각 입력값은 다음과 같은 역할을 한다.

| 입력 이름 | 값을 가져오는 곳 | 용도 |
| --- | --- | --- |
| `name` | 루트 입력 변수 | EC2 이름 구성 |
| `subnets_by_az` | Network 모듈 출력 | EC2 배치 서브넷 |
| `security_group_id` | Security 모듈 출력 | EC2 보안 그룹 연결 |
| `ami_id` | 사용자 입력 또는 AWS SSM 조회 | EC2 운영체제 이미지 |
| `instance_type` | 루트 입력 변수 | EC2 사양 |
| `instances_per_az` | 루트 입력 변수 | AZ별 EC2 생성 대수 |
| `root_volume_size_gib` | 루트 입력 변수 | 루트 EBS 용량 |
| `iam_instance_profile` | 루트 IAM 리소스 | EC2의 AWS API 접근 권한 연결 |
| `user_data` | 템플릿과 입력값의 조합 | EC2 최초 부팅 시 실행할 설정 |

### 1.1. AWS에서 조회한 값 사용

```hcl
ami_id = var.was.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.was.ami_id
```

사용자가 AMI ID를 지정했다면 해당 값을 사용하고, `null`이라면 AWS SSM Parameter Store에서 조회한 Amazon Linux 2023 AMI ID를 사용한다.

Terraform에서 `data` 블록(Data Source)은 새로운 리소스를 생성하지 않고 AWS에 이미 존재하는 리소스나 외부 정보를 조회하는 데 사용한다.

조회할 대상은 `data` 블록에서 정의하며, 조회한 결과는 `data.데이터소스유형.선언이름.속성명` 형식으로 참조한다.

따라서 `data.aws_ssm_parameter.al2023[0].value`는 `aws_ssm_parameter` 데이터 소스를 통해 조회한 `al2023`의 첫 번째 조회 결과에서 `value` 속성(AMI ID)을 가져오는 것이다.

### 1.2. 다른 모듈의 결과값으로 부팅 스크립트 구성

`templatefile()`은 템플릿 파일을 읽고 전달한 값을 채워 최종 문자열을 생성하는 Terraform 함수다.

```hcl
user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
  listen_port = var.was.service_port
  db_host     = module.rds.host
  db_port     = var.rds.port
  secret_arn  = module.rds.secret_arn
  # 나머지 설정 생략
})
```

WAS가 사용할 포트는 사용자가 미리 지정할 수 있지만, 새로 생성할 RDS의 접속 주소는 배포 전에 알 수 없다.

따라서 RDS 모듈이 반환한 접속 주소와 Secret ARN을 부팅 스크립트에 포함한다.

완성된 스크립트는 Compute 모듈에 `user_data`로 전달되며, EC2의 최초 부팅 과정에서 애플리케이션 설치와 실행, DB 접속 설정 등에 사용된다.

이때 `secret_arn`은 DB 비밀번호 자체가 아니라 인증 정보를 저장한 Secret의 식별자다. WAS는 연결된 IAM 권한을 이용해 해당 Secret을 조회한다.

### 1.3. 리소스 생성 순서와 의존성

Terraform은 `main.tf`에 작성된 순서대로 모듈을 실행하지 않는다.

예를 들어 다음과 같은 참조가 존재하면,

```hcl
subnets_by_az = module.network.subnet_ids.was
```

Terraform은 WAS EC2를 생성하려면 Network 모듈에서 필요한 서브넷 ID가 먼저 준비되어야 한다는 의존성을 자동으로 파악한다.

이러한 방식으로 값의 참조 관계를 통해 형성되는 의존성을 암시적 의존성(Implicit Dependency)이라고 한다.

반면 다음과 같이 작성하면,

```hcl
depends_on = [
  module.network,
  module.security,
  aws_iam_role_policy.was_secret
]
```

특정 모듈이나 리소스의 작업이 먼저 완료되어야 한다는 조건을 명시적으로 지정한다. 이를 명시적 의존성(Explicit Dependency)이라고 한다.

특히 IAM 정책처럼 모듈에 직접 전달하는 값은 아니지만 서버가 정상적으로 동작하기 위해 먼저 구성되어야 하는 리소스가 있을 때 사용할 수 있다.

Terraform은 이러한 의존 관계를 분석하여 생성 순서를 결정하며, 서로 의존하지 않는 리소스는 병렬로 생성할 수도 있다.

## 2. 전체 3-Tier 인프라가 구성되는 과정

각 모듈의 입력값과 출력값이 어떻게 연결되는지 이해했다면 전체 프로젝트의 구성 방식도 이해할 수 있다.

### 2.1. Network 모듈 — 인프라 배치 공간 구성

루트는 `terraform.tfvars`에서 지정한 VPC CIDR, AZ별 서브넷 CIDR, NAT 설정을 Network 모듈에 전달한다.

Network 모듈은 전달받은 값을 이용해 VPC, 서브넷, 인터넷 게이트웨이, NAT 게이트웨이, 라우팅 테이블 등을 생성한다.

생성된 VPC ID와 계층별 서브넷 ID는 `outputs.tf`를 통해 루트로 반환한다.

```text
module.network.vpc_id
module.network.subnet_ids.public
module.network.subnet_ids.web
module.network.subnet_ids.was
module.network.subnet_ids.db
```

루트는 이후 리소스를 생성할 때 이 값을 참조하여 배치할 네트워크를 결정한다.

### 2.2. Security 모듈 — 계층 간 접근 제어 구성

루트는 Network 모듈에서 반환한 VPC ID와 `terraform.tfvars`에서 지정한 접근 허용 IP, 서비스 포트 등을 Security 모듈에 전달한다.

Security 모듈은 해당 VPC 내부에 외부 ALB, WEB, 내부 ALB, WAS, DB용 보안 그룹을 생성하고 계층 간 통신 규칙을 구성한다.

생성된 보안 그룹 ID는 루트로 반환되며, 이후 EC2, ALB, RDS를 생성할 때 사용된다.

```text
module.security.security_group_ids.web
module.security.security_group_ids.was
module.security.security_group_ids.db
```

### 2.3. RDS 모듈 — 데이터베이스 구성

루트는 Network 모듈에서 반환한 DB 서브넷 ID, Security 모듈에서 반환한 DB 보안 그룹 ID, 사용자가 지정한 MySQL 사양을 RDS 모듈에 전달한다.

RDS 모듈은 DB 서브넷 그룹과 MySQL 인스턴스를 생성한다.

생성된 DB의 접속 주소와 Secret ARN은 다음과 같이 반환된다.

```text
module.rds.host
module.rds.secret_arn
```

루트는 이 값을 WAS 부팅 스크립트에 포함하여 WAS가 RDS에 접속할 수 있도록 구성한다.

### 2.4. WAS 모듈 — 애플리케이션 서버 구성

루트는 WAS용 서브넷 ID, 보안 그룹 ID, EC2 사양, RDS 접속 정보가 포함된 부팅 스크립트를 Compute 모듈에 전달한다.

Compute 모듈은 전달받은 AZ별 서브넷과 `instances_per_az`를 조합하여 EC2를 생성한다.

기본 설정에서는 두 AZ에 WAS가 한 대씩 생성되며, 생성된 EC2 ID는 다음과 같이 반환된다.

```text
module.was.instance_ids
```

루트는 이 값을 내부 ALB 모듈에 전달하여 WAS를 타깃 그룹에 등록한다.

### 2.5. 내부 ALB 모듈 — WAS 요청 분산 구성

루트는 내부 ALB용 서브넷과 보안 그룹, 리스너 포트, WAS 서비스 포트, WAS 인스턴스 ID를 ALB 모듈에 전달한다.

ALB 모듈은 내부 로드밸런서와 리스너, 타깃 그룹을 생성하고 WAS 인스턴스를 타깃으로 등록한다.

생성된 내부 ALB의 DNS 주소는 다음과 같이 반환된다.

```text
module.internal_alb.dns_name
```

루트는 이 DNS 주소를 WEB의 Nginx 부팅 스크립트에 포함한다.

### 2.6. WEB 모듈 — 웹 서버 구성

루트는 WEB용 서브넷 ID, 보안 그룹 ID, EC2 사양, 내부 ALB 주소가 포함된 Nginx 부팅 스크립트를 Compute 모듈에 전달한다.

WAS를 생성할 때 사용했던 것과 동일한 Compute 모듈이지만 전달하는 설정값이 다르기 때문에 WEB 서버가 생성된다.

Nginx는 내부 ALB의 DNS 주소를 사용하여 `/api` 요청을 WAS 계층으로 전달한다.

생성된 WEB 인스턴스 ID는 다음과 같이 반환된다.

```text
module.web.instance_ids
```

### 2.7. 외부 ALB 모듈 — 사용자 접근 구성

루트는 퍼블릭 서브넷 ID, 외부 ALB 보안 그룹, 리스너 설정, WEB 인스턴스 ID를 ALB 모듈에 전달한다.

내부 ALB를 생성할 때 사용했던 것과 동일한 ALB 모듈을 호출하지만 외부 접근이 가능하도록 설정하고 WEB 인스턴스를 타깃으로 등록한다.

루트의 `route53.tf`는 기존 Public Hosted Zone에 외부 ALB를 가리키는 Alias 레코드를 생성한다. `outputs.tf`는 이 레코드의 서비스 도메인, 리스너 프로토콜 및 포트로 `web_url`과 `api_url`을 구성한다. HTTP 80과 HTTPS 443은 URL에서 생략하며, ALB 기본 DNS는 `public_alb_dns`로 출력한다.

`waf.enabled`가 `true`이면 WAF 모듈은 외부 ALB의 ARN을 받아 Web ACL을 연결한다.

### 2.8. 전체 모듈의 값 전달 관계

```text
terraform.tfvars
        │
        ▼
Root variables.tf
        │
        ▼
Root main.tf
        │
        ├── Network 모듈
        │     └── VPC ID, Subnet ID 반환
        │
        ├── Security 모듈
        │     ├── VPC ID 입력
        │     └── Security Group ID 반환
        │
        ├── RDS 모듈
        │     ├── DB Subnet, Security Group 입력
        │     └── DB 주소, Secret ARN 반환
        │
        ├── WAS 모듈
        │     ├── Subnet, Security Group, DB 정보 입력
        │     └── WAS Instance ID 반환
        │
        ├── 내부 ALB 모듈
        │     ├── WAS Instance ID 입력
        │     └── 내부 ALB DNS 반환
        │
        ├── WEB 모듈
        │     ├── 내부 ALB DNS 입력
        │     └── WEB Instance ID 반환
        │
        └── 외부 ALB 모듈
              ├── WEB Instance ID 입력
              ├── DNS 및 Zone ID → Route 53 Alias → web_url, api_url
              ├── DNS → public_alb_dns
              └── ARN → WAF Web ACL 연결 (활성화된 경우)
```

위 구조는 모듈 간 주요 값의 전달 관계를 나타낸 것이며, 실제 리소스 생성은 Terraform이 분석한 의존성에 따라 진행된다.

서비스의 요청 경로와 배포 절차는 [프로젝트 README](../README.md), 입력값 변경은 [설정 가이드](./configuration.md)를 참고한다.
