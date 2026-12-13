# Terraform 모듈 구조와 값 전달

루트 모듈이 하위 모듈에 값을 전달하고, 각 모듈의 출력값을 다음 리소스에 연결하는 방식을 설명한다. 예제의 Terraform 파일 경로는 프로젝트 루트를 기준으로 한다.

## 목차

- [1. 모듈이란 무엇이며, 왜 사용하는가?](#1-모듈이란-무엇이며-왜-사용하는가)
- [2. 루트와 하위 모듈의 구조](#2-루트와-하위-모듈의-구조)
  - [2.1. 입력값에서 모듈 출력까지](#21-입력값에서-모듈-출력까지)
- [3. 루트 main.tf는 어떻게 모듈에 값을 전달하는가?](#3-루트-maintf는-어떻게-모듈에-값을-전달하는가)
- [4. 모듈에서 생성한 결과값은 어떻게 반환되는가?](#4-모듈에서-생성한-결과값은-어떻게-반환되는가)
- [5. var.와 module.의 차이](#5-var와-module의-차이)
- [6. 하나의 설정값을 여러 모듈에서 사용하는 방식](#6-하나의-설정값을-여러-모듈에서-사용하는-방식)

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
├── module "rds"          ───── modules/rds/
└── module "waf"          ───── modules/waf/ (선택 사항)
```

동일한 모듈을 호출하더라도 각 호출에 전달하는 입력값과 생성되는 리소스는 서로 독립적이다.

이렇게 구성하면 다음과 같이 역할을 분리할 수 있다.

- **환경별 설정값:** `terraform.tfvars`
- **입력받을 변수의 정의:** `variables.tf`
- **모듈 호출 및 리소스 간 연결:** 루트 `main.tf`
- **실제 리소스 생성 방식:** 각 모듈의 `main.tf`
- **생성된 리소스의 정보 반환:** 각 모듈의 `outputs.tf`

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
├── route53.tf
├── versions.tf
├── docs/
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
│   ├── rds/
│   └── waf/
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

### 2.1. 입력값에서 모듈 출력까지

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

## 3. 루트 main.tf는 어떻게 모듈에 값을 전달하는가?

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

### 3.1. module 블록에서 왼쪽과 오른쪽의 의미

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

### 3.2. 전달받은 값으로 실제 리소스 생성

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

## 4. 모듈에서 생성한 결과값은 어떻게 반환되는가?

지금까지는 사용자가 미리 지정한 설정값이 모듈에 전달되는 과정을 살펴보았다.

하지만 인프라를 구성하려면 사용자가 배포 전에 알 수 없는 값도 필요하다. 대표적으로 VPC ID, 서브넷 ID, 보안 그룹 ID, EC2 ID, RDS 접속 주소 등이 있다.

이러한 값은 AWS에서 리소스를 생성하거나 조회해야 알 수 있으므로, 모듈에서 `output`을 통해 외부로 제공한다.

### 4.1. VPC 생성 결과를 Security 모듈에 전달하는 과정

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

## 5. var.와 module.의 차이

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

### 5.1. module.network.subnet_ids.was의 의미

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

### 5.2. 모듈 이름은 어떻게 결정되는가?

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

### 5.3. 입력 변수와 모듈의 이름이 같은 경우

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

## 6. 하나의 설정값을 여러 모듈에서 사용하는 방식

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

배포 절차는 [프로젝트 README](../README.md), 실제 리소스 연결은 [아키텍처](./architecture.md), 환경별 입력값은 [설정 가이드](./configuration.md)를 참고한다.
