# AWS 3-Tier Terraform 모듈 구조와 값의 흐름

## 목차

- [빠른 배포 및 검증](#빠른-배포-및-검증)
- [1. 모듈이란 무엇이며, 왜 사용하는가?](#1-모듈이란-무엇이며-왜-사용하는가)
- [2. 루트와 하위 모듈의 구조](#2-루트와-하위-모듈의-구조)
- [3. terraform.tfvars와 variables.tf는 어떻게 연결되는가?](#3-terraformtfvars와-variablestf는-어떻게-연결되는가)
  - [3.1. 입력 변수 선언](#31-입력-변수-선언)
  - [3.2. 실제 값 지정](#32-실제-값-지정)
  - [3.3. 기본값과 필수값](#33-기본값과-필수값)
- [4. 루트 main.tf는 어떻게 모듈에 값을 전달하는가?](#4-루트-maintf는-어떻게-모듈에-값을-전달하는가)
  - [4.1. module 블록에서 왼쪽과 오른쪽의 의미](#41-module-블록에서-왼쪽과-오른쪽의-의미)
  - [4.2. 전달받은 값으로 실제 리소스 생성](#42-전달받은-값으로-실제-리소스-생성)
  - [4.3. 모듈에서 지원하는 리소스 설정 범위](#43-모듈에서-지원하는-리소스-설정-범위)
    - [4.3.1. 리소스 설정값을 지정하는 방식](#431-리소스-설정값을-지정하는-방식)
    - [4.3.2. 설정 항목을 기재하지 않으면 어떻게 되는가?](#432-설정-항목을-기재하지-않으면-어떻게-되는가)
    - [4.3.3. 모듈이 지원하는 설정 범위](#433-모듈이-지원하는-설정-범위)
    - [4.3.4. 모듈에서 지원하지 않는 설정을 추가하려면?](#434-모듈에서-지원하지-않는-설정을-추가하려면)
    - [4.3.5. 핵심 정리](#435-핵심-정리)
- [5. 모듈에서 생성한 결과값은 어떻게 반환되는가?](#5-모듈에서-생성한-결과값은-어떻게-반환되는가)
  - [5.1. VPC 생성 결과를 Security 모듈에 전달하는 과정](#51-vpc-생성-결과를-security-모듈에-전달하는-과정)
- [6. var.와 module.의 차이](#6-var와-module의-차이)
  - [6.1. module.network.subnet_ids.was의 의미](#61-modulenetworksubnet_idswas의-의미)
  - [6.2. 모듈 이름은 어떻게 결정되는가?](#62-모듈-이름은-어떻게-결정되는가)
  - [6.3. 입력 변수와 모듈의 이름이 같은 경우](#63-입력-변수와-모듈의-이름이-같은-경우)
- [7. 하나의 설정값을 여러 모듈에서 사용하는 방식](#7-하나의-설정값을-여러-모듈에서-사용하는-방식)
- [8. WAS 모듈에 전달하는 전체 설정의 의미](#8-was-모듈에-전달하는-전체-설정의-의미)
  - [8.1. AWS에서 조회한 값 사용](#81-aws에서-조회한-값-사용)
  - [8.2. 다른 모듈의 결과값으로 부팅 스크립트 구성](#82-다른-모듈의-결과값으로-부팅-스크립트-구성)
  - [8.3. 리소스 생성 순서와 의존성](#83-리소스-생성-순서와-의존성)
- [9. 전체 3-Tier 인프라가 구성되는 과정](#9-전체-3-tier-인프라가-구성되는-과정)
  - [9.1. Network 모듈 — 인프라 배치 공간 구성](#91-network-모듈--인프라-배치-공간-구성)
  - [9.2. Security 모듈 — 계층 간 접근 제어 구성](#92-security-모듈--계층-간-접근-제어-구성)
  - [9.3. RDS 모듈 — 데이터베이스 구성](#93-rds-모듈--데이터베이스-구성)
  - [9.4. WAS 모듈 — 애플리케이션 서버 구성](#94-was-모듈--애플리케이션-서버-구성)
  - [9.5. 내부 ALB 모듈 — WAS 요청 분산 구성](#95-내부-alb-모듈--was-요청-분산-구성)
  - [9.6. WEB 모듈 — 웹 서버 구성](#96-web-모듈--웹-서버-구성)
  - [9.7. 외부 ALB 모듈 — 사용자 접근 구성](#97-외부-alb-모듈--사용자-접근-구성)
  - [9.8. 전체 모듈의 값 전달 관계](#98-전체-모듈의-값-전달-관계)
- [10. 동일한 모듈로 여러 대의 서버를 생성하는 방법](#10-동일한-모듈로-여러-대의-서버를-생성하는-방법)
  - [10.1. 동일한 사양의 서버를 여러 대 생성](#101-동일한-사양의-서버를-여러-대-생성)
  - [10.2. 서로 다른 사양의 서버를 여러 대 생성](#102-서로-다른-사양의-서버를-여러-대-생성)
  - [10.3. 생성된 여러 서버의 ID 반환](#103-생성된-여러-서버의-id-반환)
  - [10.4. 두 방식의 차이](#104-두-방식의-차이)
- [11. 설정을 변경할 때 어느 파일을 수정해야 하는가?](#11-설정을-변경할-때-어느-파일을-수정해야-하는가)
  - [11.1. 기존 설정값을 변경하는 경우](#111-기존-설정값을-변경하는-경우)
  - [11.2. 새로운 설정 항목을 추가하는 경우](#112-새로운-설정-항목을-추가하는-경우)
- [12. 핵심 정리](#12-핵심-정리)

---

## 빠른 배포 및 검증

Terraform 1.8 이상과 AWS 자격 증명을 준비한다. Windows에서 처음 설정한다면 [AWS Terraform 환경 설정](../AWS-Terraform%20환경%20세팅/README.md)을 참고한다.

1. 이 디렉터리에서 `terraform.tfvars.example`을 `terraform.tfvars`로 복사한다. AWS 계정 ID와 리전·AZ, 접속을 허용할 공인 IPv4 CIDR, 기존 Route 53 Public Hosted Zone의 이름(`domain_name`)과 생성할 레코드 이름(`record_name`)을 실제 값으로 바꾼다. HTTPS를 사용하려면 ALB와 같은 리전에서 서비스 도메인을 포함하는 ACM 인증서의 ARN을 지정한다.
2. `terraform init` → `terraform validate` → `terraform plan` 순서로 실행한다. 생성·변경될 리소스를 확인한 뒤 `terraform apply`를 실행한다.
3. 배포 후 `terraform output -raw web_url`로 표시된 주소에 접속해 WEB 응답을 확인한다. PowerShell에서 아래 명령을 실행해 HTTP 200과 응답 본문의 `"db": "ok"`를 확인한다. 이 요청은 WEB에서 WAS를 거쳐 RDS까지 연결되는지 확인한다.

   ```powershell
   curl.exe -i (terraform output -raw api_url)
   ```

---

## 1. 모듈이란 무엇이며, 왜 사용하는가?

Terraform에서 모듈(Module)은 특정 인프라를 구성하는 코드를 하나의 단위로 묶어 재사용할 수 있도록 만든 것이다.

예를 들어 이 프로젝트에는 외부 ALB와 내부 ALB가 존재한다. 두 ALB 모두 로드밸런서, 리스너, 타깃 그룹이 필요하며, 기본적인 리소스 생성 방식은 동일하다. 달라지는 것은 배치할 서브넷, 외부 접근 허용 여부, 리스너 포트, 요청을 전달할 대상 서버 등의 설정값이다.

따라서 ALB를 생성하는 코드를 각각 작성하지 않고, `modules/alb/`에 공통 생성 코드를 작성한 뒤 루트 `main.tf`에서 서로 다른 값을 전달하여 두 번 호출한다.

WEB과 WAS도 같은 원리다. 둘 다 EC2를 생성하고 디스크와 보안 그룹을 연결해야 하므로 `modules/compute/`라는 공통 모듈을 사용한다. 다만 WEB에는 Nginx 설치 및 프록시 설정을 전달하고, WAS에는 애플리케이션 설치 및 DB 접속 설정을 전달한다.

```text
Root main.tf
│
├── module "public_alb"   ──┐
├── module "internal_alb" ──┴── modules/alb/
│
├── module "web"          ──┐
├── module "was"          ──┴── modules/compute/
│
├── module "network"      ───── modules/network/
├── module "security"     ───── modules/security/
└── module "rds"          ───── modules/rds/
```

동일한 모듈을 호출하더라도 각 호출에 전달하는 입력값과 생성되는 리소스는 서로 독립적이다.

이렇게 구성하면 다음과 같이 역할을 분리할 수 있다.

- **환경별 설정값:** `terraform.tfvars`
- **입력받을 변수의 정의:** `variables.tf`
- **모듈 호출 및 리소스 간 연결:** 루트 `main.tf`
- **실제 리소스 생성 방식:** 각 모듈의 `main.tf`
- **생성된 리소스의 정보 반환:** 각 모듈의 `outputs.tf`

---

## 2. 루트와 하위 모듈의 구조

Terraform의 모듈 구조를 이해하려면 먼저 루트 모듈(Root Module)과 하위 모듈(Child Module)을 구분해야 한다.

루트 모듈은 Terraform 명령어를 실행하는 프로젝트의 기본 디렉터리이며, 하위 모듈은 루트에서 `module` 블록을 통해 호출하는 별도의 디렉터리다.

```text
aws-three-tier-modular/
├── main.tf
├── variables.tf
├── terraform.tfvars.example
├── providers.tf
├── outputs.tf
├── iam.tf
│
├── modules/
│   ├── network/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── security/
│   ├── compute/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── alb/
│   └── rds/
│
└── templates/
    ├── web.sh.tftpl
    ├── was.sh.tftpl
    └── app.py
```

여기서 중요한 점은 **루트와 하위 모듈은 각각 독립적인 변수 영역을 가진다**는 것이다.

루트의 `variables.tf`에 선언한 변수를 하위 모듈에서 바로 사용할 수는 없다. 루트의 `main.tf`에서 모듈을 호출할 때 필요한 값을 명시적으로 전달해야 한다.

| 파일 | 역할 |
| --- | --- |
| 루트 `terraform.tfvars` | 프로젝트에서 실제 사용할 설정값 지정 |
| 루트 `variables.tf` | 프로젝트 전체에서 받을 변수의 이름, 자료형, 기본값 및 조건 선언 |
| 루트 `main.tf` | 입력값 참조, 모듈 호출, 모듈 간 입력값과 출력값 연결 |
| 모듈 `variables.tf` | 해당 모듈에서 전달받을 입력 변수 선언 |
| 모듈 `main.tf` | 전달받은 값을 이용해 실제 AWS 리소스 생성 |
| 모듈 `outputs.tf` | 생성된 리소스의 ID, 주소 등을 호출한 쪽에 반환 |
| 루트 `outputs.tf` | 최종적으로 사용자에게 제공할 결과값 정의 |

참고로 `main.tf`, `variables.tf`, `outputs.tf`라는 파일명 자체가 실행 순서를 결정하는 것은 아니다. Terraform은 동일한 디렉터리에 있는 `.tf` 파일들을 하나의 구성으로 읽으며, 관리 편의를 위해 역할에 따라 파일을 분리하는 것이다.

---

## 3. terraform.tfvars와 variables.tf는 어떻게 연결되는가?

`variables.tf`는 Terraform이 어떤 이름의 변수를 어떤 형태로 입력받을 것인지 선언하는 파일이고, `terraform.tfvars`는 해당 변수에 실제 사용할 값을 지정하는 파일이다.

두 파일을 연결하는 별도의 코드는 필요하지 않다. **Terraform이 변수 이름을 기준으로 자동으로 값을 할당하기 때문이다.**

### 3.1. 입력 변수 선언

예를 들어 루트의 `variables.tf`에는 다음과 같이 WAS 설정을 선언한다.

```hcl
variable "was" {
  type = object({
    instances_per_az     = optional(number, 1)
    instance_type        = string
    root_volume_size_gib = optional(number, 20)
    service_port         = number
    ami_id               = optional(string)
  })

  validation {
    condition     = var.was.service_port >= 1024
    error_message = "Set service_port to 1024 or higher."
  }
}
```

이 코드는 `was`라는 이름의 객체를 입력받겠다는 의미다. 객체 내부에 어떤 항목이 존재해야 하는지, 각 항목의 자료형은 무엇인지, 기본값과 유효성 검사 조건은 무엇인지 정의한다.

아직 실제로 어떤 EC2 사양을 사용할지는 정하지 않은 상태다.

### 3.2. 실제 값 지정

실제 배포에 사용할 값은 루트의 `terraform.tfvars`에서 지정한다.

```hcl
was = {
  instances_per_az     = 1
  instance_type        = "t3.micro"
  root_volume_size_gib = 20
  service_port         = 8080
  ami_id               = null
}
```

Terraform을 실행하면 `terraform.tfvars`의 `was`와 `variables.tf`의 `variable "was"`가 이름을 기준으로 연결된다.

객체 내부의 항목도 마찬가지로 이름을 기준으로 대응되며, 선언된 자료형과 조건에 맞는지 검사한다.

```text
terraform.tfvars                     variables.tf

was                            ────> variable "was"
 ├─ instances_per_az = 1       ────> optional(number, 1)
 ├─ instance_type = "..."      ────> string
 ├─ root_volume_size_gib = 20  ────> optional(number, 20)
 ├─ service_port = 8080        ────> number
 └─ ami_id = null              ────> optional(string)
```

따라서 루트의 `.tf` 파일에서는 다음과 같이 실제 값을 참조할 수 있다.

| 변수 참조 | 실제 값 |
| --- | --- |
| `var.was.instances_per_az` | `1` |
| `var.was.instance_type` | `"t3.micro"` |
| `var.was.root_volume_size_gib` | `20` |
| `var.was.service_port` | `8080` |
| `var.was.ami_id` | `null` |

이때 `var`는 Terraform에서 입력 변수를 참조하기 위한 문법이다.

`var.was.instance_type`은 `was`라는 입력 변수에서 `instance_type`이라는 항목을 가져오겠다는 의미다.

만약 `terraform.tfvars`에서 `was`가 아닌 `server`라는 이름으로 값을 지정하면 자동으로 연결되지 않는다. 변수 이름이 일치해야 하기 때문이다.

또한 실제 값이 `variables.tf` 파일에 물리적으로 기록되는 것은 아니다. Terraform이 실행될 때 변수 선언과 입력값을 읽어 내부적으로 값을 할당한다.

### 3.3. 기본값과 필수값

`variables.tf`에서 `optional(number, 1)`로 선언한 항목은 값을 생략하면 기본값인 `1`이 적용된다.

따라서 다음과 같이 필수 항목만 작성해도 된다.

```hcl
was = {
  instance_type = "t3.micro"
  service_port  = 8080
}
```

생략한 `instances_per_az`에는 `1`, `root_volume_size_gib`에는 `20`, `ami_id`에는 `null`이 적용된다.

반면 기본값이 없는 필수 항목을 누락하거나 유효성 검사 조건에 맞지 않는 값을 지정하면 오류가 발생한다.

참고로 프로젝트에 포함된 `terraform.tfvars.example`은 예시 파일이므로 Terraform이 자동으로 읽지 않는다. 실제 배포 시에는 다음과 같이 복사한 뒤 환경에 맞게 수정한다.

```bash
cp terraform.tfvars.example terraform.tfvars
```

---

## 4. 루트 main.tf는 어떻게 모듈에 값을 전달하는가?

앞의 과정에서 `terraform.tfvars`의 값이 루트 입력 변수에 할당되었다. 이제 루트의 `main.tf`는 해당 값을 실제 리소스를 생성하는 하위 모듈에 전달한다.

예를 들어 WAS를 생성하는 코드는 다음과 같다.

```hcl
module "was" {
  source = "./modules/compute"

  name                 = "${var.project_name}-was"
  subnets_by_az        = module.network.subnet_ids.was
  security_group_id    = module.security.security_group_ids.was
  instance_type        = var.was.instance_type
  instances_per_az     = var.was.instances_per_az
  root_volume_size_gib = var.was.root_volume_size_gib

  # 나머지 설정 생략
}
```

여기서 `module "was"`는 하위 모듈을 호출하면서 해당 호출에 `was`라는 이름을 부여하는 것이다.

`source = "./modules/compute"`는 실제로 사용할 모듈 코드가 어느 디렉터리에 있는지 지정한다.

즉, `modules/compute/`에 작성된 EC2 생성 코드를 사용하여 WAS 서버를 구성하겠다는 의미다.

### 4.1. module 블록에서 왼쪽과 오른쪽의 의미

다음 코드를 보면 루트와 하위 모듈 사이에서 값이 전달되는 방식을 알 수 있다.

```hcl
instance_type = var.was.instance_type
```

- **오른쪽 `var.was.instance_type`**: 루트에서 참조하는 입력값이다. `terraform.tfvars`에서 지정한 was의 instance_type인 `"t3.micro"`가 여기에 해당한다.
- **왼쪽 `instance_type`**: 호출되는 Compute 모듈(/module/Compute)에 값을 전달할 입력 이름이다.

왼쪽의 입력 이름은 `modules/compute/variables.tf`에 선언되어 있어야 한다.

```hcl
# modules/compute/variables.tf

variable "instance_type" {
  type = string
}
```

루트에서는 `var.was.instance_type`으로 참조하던 값을 Compute 모듈에서는 `var.instance_type`으로 참조한다.

같은 값이지만 루트와 하위 모듈에서 사용하는 변수 이름이 달라진 것이다.

```text
Root terraform.tfvars
    was.instance_type = "t3.micro"
                │
                │ 변수 이름을 기준으로 자동 할당
                ▼
Root variables.tf
    variable "was"
                │
                │ var.was.instance_type으로 참조
                ▼
Root main.tf
    instance_type = var.was.instance_type
                │
                │ module 블록을 통해 명시적으로 전달
                ▼
modules/compute/variables.tf
    variable "instance_type"
                │
                │ var.instance_type으로 참조
                ▼
modules/compute/main.tf
    instance_type = var.instance_type
```

여기서 두 가지 연결 방식의 차이를 구분해야 한다.

**`terraform.tfvars`에서 루트 변수로 값을 전달할 때는 변수 이름을 기준으로 자동 할당된다.**

반면 **루트에서 하위 모듈로 값을 전달할 때는 `module` 블록에서 어떤 값을 어떤 입력으로 전달할지 명시적으로 지정해야 한다.**

따라서 루트와 하위 모듈의 변수 이름이 반드시 같을 필요는 없다.

### 4.2. 전달받은 값으로 실제 리소스 생성

Compute 모듈의 `main.tf`는 전달받은 값을 AWS 리소스의 속성에 적용한다.

```hcl
# modules/compute/main.tf
# EC2 생성 원리를 설명하기 위한 단순화된 예시

resource "aws_instance" "this" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.security_group_id]

  root_block_device {
    volume_size = var.root_volume_size_gib
  }

  tags = {
    Name = var.name
  }
}
```

앞에서 전달한 설정값에 따라 EC2 사양은 `t3.micro`, 루트 디스크는 20GiB로 결정된다.

`terraform plan`을 실행하면 해당 설정으로 어떤 리소스가 생성되거나 변경될지 확인할 수 있으며, `terraform apply`를 실행하면 AWS Provider가 AWS API를 호출하여 실제 리소스를 생성한다.

결국 루트 `main.tf`는 모듈을 호출하고 필요한 값을 전달하는 역할을 하며, 실제 EC2를 생성하는 코드는 Compute 모듈 내부에 존재한다.

---

### 4.3. 모듈에서 지원하는 리소스 설정 범위

모듈 내부의 `main.tf`는 실제 리소스를 생성하기 위한 설정 틀이다.

예를 들어 EC2를 생성하려면 AMI, 인스턴스 사양(CPU, Memory), 서브넷, 보안 그룹, 디스크 등 여러 설정값이 필요하다.

하지만 모듈 내부의 `main.tf`에 EC2가 지원하는 모든 설정 항목을 기재할 필요는 없다. 리소스 생성에 필요한 필수 설정 항목과 프로젝트에서 제어하고자 하는 선택 설정 항목을 기재하면 된다.

#### 4.3.1. 리소스 설정값을 지정하는 방식

```hcl
# 파일 위치: modules/compute/main.tf
# EC2 리소스 생성 원리를 설명하기 위한 예시

resource "aws_instance" "this" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [var.security_group_id]

  root_block_device {
    volume_size = var.root_volume_size_gib
    volume_type = "gp3"
    encrypted   = true
  }
}
```

위 코드에서 EC2의 설정값은 다음과 같은 방식으로 결정된다.

| 구분 | 설정 예시 | 설명 |
| --- | --- | --- |
| 외부에서 전달받는 값 | `instance_type = var.instance_type` | 루트 모듈에서 전달받은 값을 사용 |
| 모듈 내부에서 지정하는 값 | `volume_type = "gp3"` | 모듈 내부에서 고정값을 사용 |
| 생략한 설정 항목 | `monitoring`, `key_name` 등 | AWS 또는 Provider의 기본 동작을 따름 |

즉, 리소스 생성에 필요한 모든 설정값을 외부에서 전달받을 필요는 없다. 변경이 필요한 설정은 변수로 입력받고, 공통으로 적용할 설정은 모듈 내부에서 직접 지정할 수 있다.

#### 4.3.2. 설정 항목을 기재하지 않으면 어떻게 되는가?

리소스의 설정 항목은 필수 설정과 선택 설정으로 구분된다.

| 구분 | 설정을 생략한 경우 |
| --- | --- |
| 필수 설정 항목 | 다른 방식으로도 충족되지 않으면 리소스 생성 실패 |
| 기본값이 있는 선택 설정 항목 | 기본값 적용 |
| 기본값이 없는 선택 설정 항목 | 해당 기능이 적용되지 않거나 서비스의 기본 동작을 따름 |

예를 들어 EC2를 생성할 때 루트 디스크의 용량을 별도로 지정하지 않으면 AMI의 기본 디스크 설정을 사용하고, 상세 모니터링을 지정하지 않으면 기본적으로 비활성화된다.

반면 리소스 생성에 반드시 필요한 설정값이 충족되지 않으면 Terraform 또는 AWS API에서 오류가 발생한다.

어떤 설정 항목이 필수이고 선택인지는 모듈 개발자가 결정하는 것이 아니라 Terraform Provider의 리소스 명세와 AWS API의 요구사항에 따라 결정된다.

#### 4.3.3. 모듈이 지원하는 설정 범위

```text
AWS Provider가 지원하는 전체 리소스 설정 항목
│
├── 모듈의 main.tf에 기재된 설정 항목
│   ├── 외부에서 변수로 전달받는 설정
│   ├── 모듈 내부에서 고정값으로 지정하는 설정
│   └── 다른 리소스의 참조 및 계산을 통해 결정하는 설정
│
└── 모듈의 main.tf에 기재되지 않은 설정 항목
    ├── 기본값 또는 서비스의 기본 동작 적용
    └── 필수 설정이 충족되지 않으면 오류 발생
```

예를 들어 EC2가 100개의 설정 항목을 지원한다고 가정하면, 모듈 내부의 `main.tf`에는 프로젝트에 필요한 30개의 설정 항목만 기재할 수 있다.

나머지 70개의 설정 항목은 해당 모듈에서 직접 제어하지 않는 것이다.

따라서 동일한 EC2 생성 모듈이라도 개발자가 어떤 설정 항목까지 구현했는지에 따라 모듈이 제어할 수 있는 범위가 달라진다.

#### 4.3.4. 모듈에서 지원하지 않는 설정을 추가하려면?

예를 들어 기존 Compute 모듈에서 EC2의 상세 모니터링 설정을 지원하지 않는다면, `modules/compute/main.tf`에 해당 설정 항목을 추가해야 한다.

```hcl
# 파일 위치: modules/compute/main.tf

resource "aws_instance" "this" {
  # 기존 설정 생략

  monitoring = var.monitoring
}
```

해당 설정값을 `terraform.tfvars`에서 변경할 수 있도록 구성하려면 루트와 하위 모듈의 입력 변수 선언 및 값 전달 과정도 추가해야 한다.

```text
terraform.tfvars
    실제 설정값 지정
        ↓
Root variables.tf
    루트 입력 변수 선언
        ↓
Root main.tf
    모듈에 설정값 전달
        ↓
modules/compute/variables.tf
    모듈 입력 변수 선언
        ↓
modules/compute/main.tf
    실제 리소스 설정에 적용
```

반대로 모든 EC2에 동일한 설정을 적용할 목적이라면 모듈 내부의 `main.tf`에 `monitoring = true`와 같이 고정값으로 지정하는 것만으로도 충분하다.

새로운 설정 항목을 추가하는 구체적인 파일별 수정 과정은 11.2에서 설명한다.

#### 4.3.5. 핵심 정리

- Provider는 해당 리소스가 지원하는 전체 설정 항목을 정의한다.
- 모듈 내부의 `main.tf`는 그중 프로젝트에 필요한 설정 항목을 구현한다.
- 필수 설정 항목은 반드시 충족되어야 하지만, 선택 설정 항목은 생략할 수 있다.
- 모듈 내부에서 고정값으로 관리할 설정과 외부에서 전달받을 설정을 구분하여 설계한다.
- 모듈에서 지원하지 않는 설정을 제어하려면 모듈 코드를 수정하거나 확장해야 한다.

결국 모듈화는 단순히 리소스 생성 코드를 분리하는 것이 아니라, 해당 리소스의 설정 범위와 외부에서 제어할 수 있는 범위를 정의하고 이를 재사용할 수 있도록 만드는 것이다.

**참고 공식 문서**

- [Terraform AWS Provider - EC2 Instance](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance)

---

## 5. 모듈에서 생성한 결과값은 어떻게 반환되는가?

지금까지는 사용자가 미리 지정한 설정값이 모듈에 전달되는 과정을 살펴보았다.

하지만 인프라를 구성하려면 사용자가 배포 전에 알 수 없는 값도 필요하다. 대표적으로 VPC ID, 서브넷 ID, 보안 그룹 ID, EC2 ID, RDS 접속 주소 등이 있다.

이러한 값은 AWS에서 리소스를 생성하거나 조회해야 알 수 있으므로, 모듈에서 `output`을 통해 외부로 제공한다.

### 5.1. VPC 생성 결과를 Security 모듈에 전달하는 과정

먼저 `terraform.tfvars`에서 VPC의 CIDR을 지정한다.

```hcl
network = {
  vpc_cidr = "10.30.0.0/16"
  # 나머지 설정 생략
}
```

루트 `main.tf`는 해당 값을 Network 모듈에 전달한다.

```hcl
module "network" {
  source = "./modules/network"

  vpc_cidr = var.network.vpc_cidr
  # 나머지 설정 생략
}
```

Network 모듈은 전달받은 CIDR로 VPC를 생성한다.

```hcl
# modules/network/main.tf

resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr
}
```

AWS에서 VPC가 생성되면 고유한 VPC ID가 부여된다. 모듈 내부에서는 `aws_vpc.this.id`로 해당 값을 참조할 수 있다.

이 값을 루트에서도 사용할 수 있도록 `outputs.tf`에 정의한다.

```hcl
# modules/network/outputs.tf

output "vpc_id" {
  value = aws_vpc.this.id
}
```

이제 루트에서는 `module.network.vpc_id`라는 문법으로 Network 모듈이 반환한 VPC ID를 참조할 수 있다.

```hcl
# Root main.tf

module "security" {
  source = "./modules/security"

  vpc_id = module.network.vpc_id
  # 나머지 설정 생략
}
```

Security 모듈은 전달받은 VPC ID를 사용하여 해당 VPC 내부에 보안 그룹을 생성한다.

```text
terraform.tfvars
    VPC CIDR 지정
          │
          ▼
module.network
    VPC 생성
          │
          ▼
Network 모듈의 outputs.tf
    vpc_id 반환
          │
          ▼
Root main.tf
    module.network.vpc_id 참조
          │
          ▼
module.security
    전달받은 VPC ID로 보안 그룹 생성
```

이처럼 루트 `main.tf`는 하나의 모듈에서 생성한 결과값을 다른 모듈의 입력값으로 전달함으로써 리소스들을 연결한다.

---

## 6. var.와 module.의 차이

루트 `main.tf`에는 다음과 같이 서로 다른 방식으로 값을 참조하는 코드가 존재한다.

```hcl
module "was" {
  source = "./modules/compute"

  instance_type     = var.was.instance_type
  subnets_by_az     = module.network.subnet_ids.was
  security_group_id = module.security.security_group_ids.was
}
```

`var.`와 `module.`은 서로 다른 대상을 참조한다.

- `var.`는 현재 모듈에 선언된 입력 변수를 참조한다.
- `module.`은 현재 모듈에서 호출한 하위 모듈의 출력값을 참조한다.

### 6.1. module.network.subnet_ids.was의 의미

```hcl
subnets_by_az = module.network.subnet_ids.was
```

오른쪽의 참조를 각각 구분하면 다음과 같다.

| 구성 | 의미 |
| --- | --- |
| `module` | 하위 모듈을 참조하는 Terraform 문법 |
| `network` | 루트에서 `module "network"`로 선언한 모듈의 이름 |
| `subnet_ids` | Network 모듈에서 `output "subnet_ids"`로 반환한 값 |
| `was` | 반환된 데이터 중 WAS에 해당하는 항목 |

Network 모듈이 다음과 같은 구조로 서브넷 ID를 반환한다고 가정한다.

```hcl
{
  web = {
    "ap-northeast-2a" = "subnet-111"
    "ap-northeast-2c" = "subnet-222"
  }

  was = {
    "ap-northeast-2a" = "subnet-333"
    "ap-northeast-2c" = "subnet-444"
  }
}
```

이때 `module.network.subnet_ids.was`를 참조하면 WAS에 해당하는 서브넷 ID만 가져오게 된다.

```hcl
{
  "ap-northeast-2a" = "subnet-333"
  "ap-northeast-2c" = "subnet-444"
}
```

루트는 이 값을 Compute 모듈의 `subnets_by_az` 입력으로 전달한다. Compute 모듈은 전달받은 서브넷 ID를 사용하여 각 AZ의 WAS 서브넷에 EC2를 생성한다.

### 6.2. 모듈 이름은 어떻게 결정되는가?

다음 코드에서 `network`는 Terraform에 미리 정의된 이름이 아니라 개발자가 지정한 모듈 호출 이름이다.

```hcl
module "network" {
  source = "./modules/network"
}
```

만약 모듈 호출 이름을 다음과 같이 지정한다면,

```hcl
module "my_network" {
  source = "./modules/network"
}
```

출력값을 참조할 때도 다음과 같이 작성해야 한다.

```hcl
module.my_network.subnet_ids.was
```

즉, `module.` 뒤에 작성하는 이름은 모듈의 디렉터리 이름이 아니라 `module "이름"`에서 선언한 이름을 기준으로 결정된다.

### 6.3. 입력 변수와 모듈의 이름이 같은 경우

이 프로젝트에서는 `was`, `network`, `internal_alb` 등의 이름이 입력 변수와 모듈 이름에 동일하게 사용된다.

하지만 이름이 같더라도 서로 다른 대상이다.

| 참조 | 의미 |
| --- | --- |
| `var.network` | 사용자가 입력한 네트워크 설정 |
| `module.network` | Network 모듈 호출 |
| `var.was` | 사용자가 입력한 WAS 설정 |
| `module.was` | WAS를 생성하는 Compute 모듈 호출 |
| `var.internal_alb` | 사용자가 입력한 내부 ALB 설정 |
| `module.internal_alb` | 내부 ALB를 생성하는 모듈 호출 |
| `module.internal_alb.dns_name` | 내부 ALB 모듈에서 반환한 DNS 주소 |

입력 변수와 모듈의 이름이 같다고 자동으로 연결되는 것은 아니다. 루트 `main.tf`의 `module` 블록에서 입력값을 명시적으로 전달해야 연결된다.

---

## 7. 하나의 설정값을 여러 모듈에서 사용하는 방식

루트 `main.tf`는 하나의 입력값을 여러 모듈에 전달할 수도 있으며, 전달하는 모듈마다 입력 이름이 달라도 된다.

예를 들어 WAS의 서비스 포트는 `terraform.tfvars`에서 다음과 같이 지정한다.

```hcl
was = {
  service_port = 8080
  # 나머지 설정 생략
}
```

내부 ALB를 생성할 때는 해당 값을 `target_port`라는 이름으로 전달한다.

```hcl
module "internal_alb" {
  source = "./modules/alb"

  listener_port = var.internal_alb.listener_port
  target_port   = var.was.service_port

  # 나머지 설정 생략
}
```

내부 ALB의 리스너 포트가 80이고 WAS의 서비스 포트가 8080이면, ALB는 WEB의 요청을 80번 포트에서 받아 WAS의 8080번 포트로 전달하도록 구성된다.

동시에 루트는 같은 `var.was.service_port` 값을 WAS의 부팅 스크립트와 보안 그룹 설정에도 전달한다.

```text
terraform.tfvars
    was.service_port = 8080
              │
              ▼
Root main.tf
    var.was.service_port
              │
              ├── 내부 ALB 모듈
              │     타깃 그룹 포트 = 8080
              │
              ├── WAS 부팅 스크립트
              │     애플리케이션 포트 = 8080
              │
              └── Security 모듈
                    WAS 허용 포트 = 8080
```

이렇게 구성하면 WAS의 서비스 포트를 변경할 때 세 곳의 코드를 각각 수정할 필요가 없다.

`terraform.tfvars`에서 `was.service_port`만 변경하면 해당 값을 참조하는 모든 설정에 변경 사항이 반영된다.

다만 실제 리소스에 변경 사항을 적용할 때 기존 리소스가 수정되는지, 재생성되는지는 해당 리소스의 특성과 Terraform 설정에 따라 달라지므로 `terraform plan`을 확인해야 한다.

---

## 8. WAS 모듈에 전달하는 전체 설정의 의미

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

### 8.1. AWS에서 조회한 값 사용

```hcl
ami_id = var.was.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.was.ami_id
```

사용자가 AMI ID를 지정했다면 해당 값을 사용하고, `null`이라면 AWS SSM Parameter Store에서 조회한 Amazon Linux 2023 AMI ID를 사용한다.

Terraform에서 `data` 블록(Data Source)은 새로운 리소스를 생성하지 않고 AWS에 이미 존재하는 리소스나 외부 정보를 조회하는 데 사용한다.

조회할 대상은 `data` 블록에서 정의하며, 조회한 결과는 `data.데이터소스유형.선언이름.속성명` 형식으로 참조한다.

따라서 `data.aws_ssm_parameter.al2023[0].value`는 `aws_ssm_parameter` 데이터 소스를 통해 조회한 `al2023`의 첫 번째 조회 결과에서 `value` 속성(AMI ID)을 가져오는 것이다.

### 8.2. 다른 모듈의 결과값으로 부팅 스크립트 구성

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

### 8.3. 리소스 생성 순서와 의존성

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

---

## 9. 전체 3-Tier 인프라가 구성되는 과정

각 모듈의 입력값과 출력값이 어떻게 연결되는지 이해했다면 전체 프로젝트의 구성 방식도 이해할 수 있다.

### 9.1. Network 모듈 — 인프라 배치 공간 구성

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

### 9.2. Security 모듈 — 계층 간 접근 제어 구성

루트는 Network 모듈에서 반환한 VPC ID와 `terraform.tfvars`에서 지정한 접근 허용 IP, 서비스 포트 등을 Security 모듈에 전달한다.

Security 모듈은 해당 VPC 내부에 외부 ALB, WEB, 내부 ALB, WAS, DB용 보안 그룹을 생성하고 계층 간 통신 규칙을 구성한다.

생성된 보안 그룹 ID는 루트로 반환되며, 이후 EC2, ALB, RDS를 생성할 때 사용된다.

```text
module.security.security_group_ids.web
module.security.security_group_ids.was
module.security.security_group_ids.db
```

### 9.3. RDS 모듈 — 데이터베이스 구성

루트는 Network 모듈에서 반환한 DB 서브넷 ID, Security 모듈에서 반환한 DB 보안 그룹 ID, 사용자가 지정한 MySQL 사양을 RDS 모듈에 전달한다.

RDS 모듈은 DB 서브넷 그룹과 MySQL 인스턴스를 생성한다.

생성된 DB의 접속 주소와 Secret ARN은 다음과 같이 반환된다.

```text
module.rds.host
module.rds.secret_arn
```

루트는 이 값을 WAS 부팅 스크립트에 포함하여 WAS가 RDS에 접속할 수 있도록 구성한다.

### 9.4. WAS 모듈 — 애플리케이션 서버 구성

루트는 WAS용 서브넷 ID, 보안 그룹 ID, EC2 사양, RDS 접속 정보가 포함된 부팅 스크립트를 Compute 모듈에 전달한다.

Compute 모듈은 전달받은 AZ별 서브넷과 `instances_per_az`를 조합하여 EC2를 생성한다.

기본 설정에서는 두 AZ에 WAS가 한 대씩 생성되며, 생성된 EC2 ID는 다음과 같이 반환된다.

```text
module.was.instance_ids
```

루트는 이 값을 내부 ALB 모듈에 전달하여 WAS를 타깃 그룹에 등록한다.

### 9.5. 내부 ALB 모듈 — WAS 요청 분산 구성

루트는 내부 ALB용 서브넷과 보안 그룹, 리스너 포트, WAS 서비스 포트, WAS 인스턴스 ID를 ALB 모듈에 전달한다.

ALB 모듈은 내부 로드밸런서와 리스너, 타깃 그룹을 생성하고 WAS 인스턴스를 타깃으로 등록한다.

생성된 내부 ALB의 DNS 주소는 다음과 같이 반환된다.

```text
module.internal_alb.dns_name
```

루트는 이 DNS 주소를 WEB의 Nginx 부팅 스크립트에 포함한다.

### 9.6. WEB 모듈 — 웹 서버 구성

루트는 WEB용 서브넷 ID, 보안 그룹 ID, EC2 사양, 내부 ALB 주소가 포함된 Nginx 부팅 스크립트를 Compute 모듈에 전달한다.

WAS를 생성할 때 사용했던 것과 동일한 Compute 모듈이지만 전달하는 설정값이 다르기 때문에 WEB 서버가 생성된다.

Nginx는 내부 ALB의 DNS 주소를 사용하여 `/api` 요청을 WAS 계층으로 전달한다.

생성된 WEB 인스턴스 ID는 다음과 같이 반환된다.

```text
module.web.instance_ids
```

### 9.7. 외부 ALB 모듈 — 사용자 접근 구성

루트는 퍼블릭 서브넷 ID, 외부 ALB 보안 그룹, 리스너 설정, WEB 인스턴스 ID를 ALB 모듈에 전달한다.

내부 ALB를 생성할 때 사용했던 것과 동일한 ALB 모듈을 호출하지만 외부 접근이 가능하도록 설정하고 WEB 인스턴스를 타깃으로 등록한다.

루트의 `route53.tf`는 기존 Public Hosted Zone에 외부 ALB를 가리키는 Alias 레코드를 생성한다. `outputs.tf`는 이 레코드의 서비스 도메인, 리스너 프로토콜 및 포트로 `web_url`과 `api_url`을 구성한다. HTTP 80과 HTTPS 443은 URL에서 생략하며, ALB 기본 DNS는 `public_alb_dns`로 출력한다.

`waf.enabled`가 `true`이면 WAF 모듈은 외부 ALB의 ARN을 받아 Web ACL을 연결한다.

### 9.8. 전체 모듈의 값 전달 관계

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

최종적으로 배포된 인프라에서 사용자의 요청은 다음과 같은 경로로 전달된다.

```text
사용자
   │
   ▼
외부 ALB
   │
   ▼
WEB (Nginx)
   │
   ▼
내부 ALB
   │
   ▼
WAS (Application)
   │
   ▼
RDS (MySQL)
```

이 경로가 동작할 수 있는 이유는 각 모듈에서 생성된 리소스의 주소, ID, 포트 등의 정보를 루트 `main.tf`에서 다음 구성 요소에 필요한 입력값으로 연결했기 때문이다.

---

## 10. 동일한 모듈로 여러 대의 서버를 생성하는 방법

모듈을 한 번 호출한다고 반드시 리소스가 하나만 생성되는 것은 아니다.

모듈 내부에서 `count` 또는 `for_each` 등의 반복 생성 기능을 사용하면 하나의 모듈 호출로 여러 리소스를 생성할 수 있다.

- `count`: 지정한 숫자만큼 리소스를 반복 생성한다.
- `for_each`: Map 또는 Set의 각 항목을 기준으로 리소스를 반복 생성한다.

### 10.1. 동일한 사양의 서버를 여러 대 생성

현재 프로젝트에서는 `instances_per_az`를 통해 AZ별 서버 생성 대수를 지정하며, 인스턴스 사양과 디스크 용량은 모든 서버에 공통으로 적용한다.

**① 루트 `variables.tf` — 입력 변수 선언**

```hcl
# ./variables.tf

variable "was" {
  type = object({
    instances_per_az     = optional(number, 1)
    instance_type        = string
    root_volume_size_gib = optional(number, 20)
    service_port         = number
    ami_id               = optional(string)
  })
}
```

**② 루트 `terraform.tfvars` — 실제 설정값 지정**

```hcl
# ./terraform.tfvars

was = {
  instances_per_az     = 2
  instance_type        = "t3.micro"
  root_volume_size_gib = 20
  service_port         = 8080
  ami_id               = null
}
```

Terraform은 변수 이름을 기준으로 `terraform.tfvars`의 값을 루트 입력 변수에 자동 할당한다.

**③ 루트 `main.tf` — Compute 모듈에 값 전달**

```hcl
# ./main.tf

module "was" {
  source = "./modules/compute"

  subnets_by_az        = module.network.subnet_ids.was
  instances_per_az     = var.was.instances_per_az
  instance_type        = var.was.instance_type
  root_volume_size_gib = var.was.root_volume_size_gib

  # 나머지 설정 생략
}
```

루트는 사용자가 지정한 서버 대수와 사양, Network 모듈에서 반환한 AZ별 서브넷 ID를 Compute 모듈에 전달한다.

**④ Compute 모듈의 `variables.tf` — 전달받을 변수 선언**

```hcl
# ./modules/compute/variables.tf

variable "subnets_by_az" {
  type = map(string)
}

variable "instances_per_az" {
  type = number
}

variable "instance_type" {
  type = string
}

variable "root_volume_size_gib" {
  type = number
}
```

루트에서 `var.was.instances_per_az`로 참조하던 값은 Compute 모듈 내부에서 `var.instances_per_az`로 참조한다.

**⑤ Compute 모듈의 `main.tf` — EC2 반복 생성**

```hcl
# ./modules/compute/main.tf
# 반복 생성 원리를 설명하기 위한 예시

locals {
  instances = merge([
    for az, subnet_id in var.subnets_by_az : {
      for index in range(var.instances_per_az) :
      "${az}-${index + 1}" => subnet_id
    }
  ]...)
}

resource "aws_instance" "this" {
  for_each = local.instances

  subnet_id     = each.value
  instance_type = var.instance_type

  root_block_device {
    volume_size = var.root_volume_size_gib
  }

  # 나머지 설정 생략
}
```

`locals`에서 AZ별 서브넷과 서버 생성 대수를 조합하여 생성할 서버 목록을 만들고, `for_each`를 통해 목록의 각 항목마다 EC2를 생성한다.

인스턴스 사양과 디스크 용량은 공통 변수인 `var.instance_type`, `var.root_volume_size_gib`를 사용하므로 모든 서버에 동일하게 적용된다.

**생성 결과**

```text
ap-northeast-2a
 ├── WAS 1 : t3.micro / 20GiB
 └── WAS 2 : t3.micro / 20GiB

ap-northeast-2c
 ├── WAS 1 : t3.micro / 20GiB
 └── WAS 2 : t3.micro / 20GiB
```

| instances_per_az | AZ 수 | 전체 WAS 대수 |
| --- | --- | --- |
| 1 | 2 | 2대 |
| 2 | 2 | 4대 |
| 3 | 2 | 6대 |

이처럼 모듈 내부에 반복 생성 로직이 구성되어 있으면 루트 `main.tf`를 수정하지 않고 `terraform.tfvars`의 `instances_per_az`만 변경하여 서버 대수를 조정할 수 있다.

---

### 10.2. 서로 다른 사양의 서버를 여러 대 생성

현재 프로젝트에서는 `was.instance_type`이 하나의 문자열로 선언되어 있으므로 모든 WAS에 동일한 사양이 적용된다.

서버마다 서로 다른 사양을 지정하려면 서버별 설정을 입력받을 수 있도록 변수 구조와 모듈 내부의 반복 생성 방식을 변경해야 한다.

**① 루트 `variables.tf` — 서버별 입력 변수 선언**

```hcl
# ./variables.tf

variable "was_instances" {
  type = map(object({
    az                   = string
    instance_type        = string
    root_volume_size_gib = number
  }))
}
```

`map(object(...))`는 서버 이름을 Key로 사용하고, 각 서버의 설정을 객체 형태로 관리할 수 있는 자료형이다.

**② 루트 `terraform.tfvars` — 서버별 설정값 지정**

```hcl
# ./terraform.tfvars

was_instances = {
  was-01 = {
    az                   = "ap-northeast-2a"
    instance_type        = "t3.micro"
    root_volume_size_gib = 20
  }

  was-02 = {
    az                   = "ap-northeast-2c"
    instance_type        = "t3.small"
    root_volume_size_gib = 50
  }
}
```

기존 방식과 달리 서버마다 개별적인 설정값을 지정한다. Map에 정의한 항목의 개수가 곧 생성할 서버 대수가 된다.

**③ 루트 `main.tf` — 서버별 설정 전체를 모듈에 전달**

```hcl
# ./main.tf

module "was" {
  source = "./modules/compute"

  instances     = var.was_instances
  subnets_by_az = module.network.subnet_ids.was

  # 나머지 설정 생략
}
```

`instances = var.was_instances`를 통해 서버별 설정이 포함된 Map 전체를 Compute 모듈에 전달한다.

**④ Compute 모듈의 `variables.tf` — 전달받을 변수 선언**

```hcl
# ./modules/compute/variables.tf

variable "instances" {
  type = map(object({
    az                   = string
    instance_type        = string
    root_volume_size_gib = number
  }))
}

variable "subnets_by_az" {
  type = map(string)
}
```

루트에서 `var.was_instances`로 참조하던 서버별 설정을 Compute 모듈 내부에서는 `var.instances`로 참조한다.

**⑤ Compute 모듈의 `main.tf` — 서버별 사양을 적용하여 반복 생성**

```hcl
# ./modules/compute/main.tf

resource "aws_instance" "this" {
  for_each = var.instances

  instance_type = each.value.instance_type
  subnet_id     = var.subnets_by_az[each.value.az]

  root_block_device {
    volume_size = each.value.root_volume_size_gib
  }

  tags = {
    Name = each.key
  }

  # 나머지 설정 생략
}
```

`for_each = var.instances`는 전달받은 서버별 설정 Map의 각 항목을 기준으로 EC2를 생성한다.

- `each.key`: 현재 생성하는 서버의 이름
- `each.value`: 현재 생성하는 서버의 전체 설정
- `each.value.instance_type`: 현재 서버의 인스턴스 사양
- `each.value.az`: 현재 서버가 배치될 AZ

공통 변수인 `var.instance_type`을 사용하는 기존 방식과 달리 `each.value.instance_type`을 사용하므로 서버마다 서로 다른 사양을 적용할 수 있다.

**생성 결과**

| 서버 이름 | AZ | 인스턴스 사양 | 디스크 |
| --- | --- | --- | --- |
| was-01 | ap-northeast-2a | t3.micro | 20GiB |
| was-02 | ap-northeast-2c | t3.small | 50GiB |

이러한 구조를 미리 구성해 놓으면 이후에는 `terraform.tfvars`에 서버별 설정을 추가하거나 수정하는 것만으로 여러 서버를 관리할 수 있다.

단, 위 코드는 기존 모듈을 변경하는 경우의 예시다. 현재 프로젝트에 그대로 적용하려면 루트와 Compute 모듈의 변수 선언 및 생성 로직을 변경하고, 같은 모듈을 사용하는 WEB 구성의 호환성도 확인해야 한다.

---

### 10.3. 생성된 여러 서버의 ID 반환

두 방식 모두 Compute 모듈의 `outputs.tf`에서 인스턴스 이름을 키로, EC2 ID를 값으로 하는 맵을 반환할 수 있다.

```hcl
# ./modules/compute/outputs.tf

output "instance_ids" {
  value = { for name, instance in aws_instance.this : name => instance.id }
}
```

루트 `main.tf`에서는 반환된 EC2 ID 맵을 내부 ALB 모듈에 전달한다.

```hcl
# ./main.tf

module "internal_alb" {
  source = "./modules/alb"

  target_ids = module.was.instance_ids

  # 나머지 설정 생략
}
```

따라서 서버 대수가 증가하더라도 생성된 서버의 ID를 ALB 모듈에 전달하여 타깃 그룹에 등록할 수 있다.

### 10.4. 두 방식의 차이

| 구분 | 동일한 사양 | 서로 다른 사양 |
| --- | --- | --- |
| 입력 변수 구조 | `object(...)` | `map(object(...))` |
| 서버 대수 결정 | AZ 수 × instances_per_az | Map의 항목 수 |
| 반복 생성 기준 | AZ별 서버 목록 | 서버별 설정 Map |
| 사양 참조 | `var.instance_type` | `each.value.instance_type` |
| 서버 추가 | 생성 대수 증가 | 서버 설정 항목 추가 |

두 방식 모두 루트 `main.tf`에서 모듈을 한 번만 호출하여 여러 대의 서버를 생성한다.

핵심은 **루트 `variables.tf`에서 어떤 형태의 값을 입력받고, 루트 `main.tf`에서 해당 값을 모듈에 전달하며, 모듈 내부에서 전달받은 값을 어떻게 반복 처리하도록 설계했는가**에 있다.

이러한 구조가 미리 구성되어 있어야 `terraform.tfvars`의 설정값만 변경하여 여러 리소스를 생성하고 관리할 수 있다.

## 11. 설정을 변경할 때 어느 파일을 수정해야 하는가?

Terraform의 모듈 구조를 사용하는 목적은 환경별 설정값과 리소스 생성 로직을 분리하는 것이다.

따라서 변경하려는 내용이 기존 설정값인지, 새로운 입력 항목인지, 리소스의 생성 방식인지에 따라 수정해야 할 파일이 달라진다.

| 변경하려는 내용 | 수정할 위치 |
| --- | --- |
| EC2 사양 변경 | `terraform.tfvars` |
| WEB/WAS 서버 대수 변경 | `terraform.tfvars` |
| WAS 서비스 포트 변경 | `terraform.tfvars` |
| VPC 및 서브넷 CIDR 변경 | `terraform.tfvars` |
| RDS 사양 및 백업 기간 변경 | `terraform.tfvars` |
| 입력 변수의 자료형, 기본값, 검증 조건 변경 | 루트 `variables.tf` |
| 모듈 간 입력값 및 출력값 연결 변경 | 루트 `main.tf` |
| 새로운 모듈 호출 추가 | 루트 `main.tf` |
| EC2 생성 및 디스크 구성 방식 변경 | `modules/compute/main.tf` |
| 보안 그룹의 통신 규칙 변경 | `modules/security/main.tf` |
| ALB 생성 방식 변경 | `modules/alb/main.tf` |
| 모듈이 반환하는 정보 추가 | 해당 모듈의 `outputs.tf` |
| Nginx 프록시 동작 변경 | `templates/web.sh.tftpl` |
| WAS 설치 및 실행 방식 변경 | `templates/was.sh.tftpl` |

### 11.1. 기존 설정값을 변경하는 경우

예를 들어 WAS 포트를 8080에서 8081로 변경하려면 `terraform.tfvars`만 수정하면 된다.

```hcl
was = {
  service_port = 8081
  # 나머지 설정 생략
}
```

루트 `main.tf`에서 이미 이 값을 WAS 부팅 스크립트, 내부 ALB 타깃 포트, 보안 그룹 허용 포트에 전달하도록 구성했기 때문이다.

### 11.2. 새로운 설정 항목을 추가하는 경우

기존에 존재하지 않는 설정을 `terraform.tfvars`에서 관리하고 싶다면 다음과 같은 연결을 추가해야 한다.

```text
1. Root variables.tf
   새로운 입력 변수 또는 객체의 속성 선언

2. terraform.tfvars
   새로 선언한 변수에 실제 값 지정

3. Root main.tf
   해당 값을 필요한 모듈에 전달

4. Module variables.tf
   모듈에서 전달받을 입력 변수 선언

5. Module main.tf
   전달받은 값을 실제 리소스 속성에 적용
```

이 과정이 구성되어야 `terraform.tfvars`에서 지정한 새로운 값이 실제 AWS 리소스에 반영될 수 있다.

단순히 `terraform.tfvars`에 새로운 항목을 작성하는 것만으로는 Terraform이 그 값을 어느 리소스의 어떤 속성에 사용해야 하는지 알 수 없다.

---

## 12. 핵심 정리

Terraform의 모듈 구조는 입력값을 정의하고, 필요한 모듈에 전달하고, 생성된 결과값을 다시 다른 모듈에 전달하여 전체 인프라를 구성하는 방식이다.

```text
terraform.tfvars
    실제 사용할 값 지정
            │
            │ 변수 이름을 기준으로 자동 할당
            ▼
Root variables.tf
    입력 변수 선언 및 검증
            │
            │ var.변수명으로 참조
            ▼
Root main.tf
    모듈 호출 및 입력값 전달
            │
            │ module 블록으로 명시적 전달
            ▼
Module variables.tf
    모듈 입력 변수 선언
            │
            ▼
Module main.tf
    실제 AWS 리소스 생성
            │
            ▼
Module outputs.tf
    생성된 리소스 정보 반환
            │
            │ module.모듈명.출력명으로 참조
            ▼
Root main.tf
    반환값을 다른 모듈의 입력으로 전달
```

여기서 반드시 구분해야 하는 것은 다음 세 가지다.

- `var.변수명`은 현재 모듈에 입력된 값을 참조하는 문법이다.
- `module.모듈명.출력명`은 호출한 하위 모듈이 반환한 값을 참조하는 문법이다.
- `module` 블록은 하위 모듈을 호출하면서 해당 모듈에 필요한 입력값을 전달하는 역할을 한다.

결국 **루트 `main.tf`는 전체 인프라를 조립하고 연결하는 코드이며, 각 하위 모듈의 `main.tf`는 인프라의 개별 구성 요소를 만드는 코드다.**

이러한 구조를 통해 리소스 생성 코드를 반복해서 작성하지 않고도 동일한 모듈을 여러 번 호출할 수 있으며, 기존에 정의된 환경별 설정은 `terraform.tfvars`만 수정하여 관리할 수 있다.
