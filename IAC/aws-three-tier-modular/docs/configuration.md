# AWS 3-Tier Terraform 설정 가이드

환경별 입력값을 지정하고 WEB과 WAS의 인스턴스 수와 사양을 조정하는 방법을 설명한다. 예제의 Terraform 파일 경로는 프로젝트 루트를 기준으로 한다.

## 목차

- [1. terraform.tfvars와 variables.tf는 어떻게 연결되는가?](#1-terraformtfvars와-variablestf는-어떻게-연결되는가)
- [2. 모듈에서 지원하는 리소스 설정 범위](#2-모듈에서-지원하는-리소스-설정-범위)
- [3. 동일한 모듈로 여러 대의 서버를 생성하는 방법](#3-동일한-모듈로-여러-대의-서버를-생성하는-방법)
- [4. 설정을 변경할 때 어느 파일을 수정해야 하는가?](#4-설정을-변경할-때-어느-파일을-수정해야-하는가)

## 1. terraform.tfvars와 variables.tf는 어떻게 연결되는가?

`variables.tf`는 Terraform이 어떤 이름의 변수를 어떤 형태로 입력받을 것인지 선언하는 파일이고, `terraform.tfvars`는 해당 변수에 실제 사용할 값을 지정하는 파일이다.

두 파일을 연결하는 별도의 코드는 필요하지 않다. **Terraform이 변수 이름을 기준으로 자동으로 값을 할당하기 때문이다.**

### 1.1. 입력 변수 선언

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

### 1.2. 실제 값 지정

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

### 1.3. 기본값과 필수값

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

## 2. 모듈에서 지원하는 리소스 설정 범위

모듈 내부의 `main.tf`는 실제 리소스를 생성하기 위한 설정 틀이다.

예를 들어 EC2를 생성하려면 AMI, 인스턴스 사양(CPU, Memory), 서브넷, 보안 그룹, 디스크 등 여러 설정값이 필요하다.

하지만 모듈 내부의 `main.tf`에 EC2가 지원하는 모든 설정 항목을 기재할 필요는 없다. 리소스 생성에 필요한 필수 설정 항목과 프로젝트에서 제어하고자 하는 선택 설정 항목을 기재하면 된다.

### 2.1. 리소스 설정값을 지정하는 방식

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

### 2.2. 설정 항목을 기재하지 않으면 어떻게 되는가?

리소스의 설정 항목은 필수 설정과 선택 설정으로 구분된다.

| 구분 | 설정을 생략한 경우 |
| --- | --- |
| 필수 설정 항목 | 다른 방식으로도 충족되지 않으면 리소스 생성 실패 |
| 기본값이 있는 선택 설정 항목 | 기본값 적용 |
| 기본값이 없는 선택 설정 항목 | 해당 기능이 적용되지 않거나 서비스의 기본 동작을 따름 |

예를 들어 EC2를 생성할 때 루트 디스크의 용량을 별도로 지정하지 않으면 AMI의 기본 디스크 설정을 사용하고, 상세 모니터링을 지정하지 않으면 기본적으로 비활성화된다.

반면 리소스 생성에 반드시 필요한 설정값이 충족되지 않으면 Terraform 또는 AWS API에서 오류가 발생한다.

어떤 설정 항목이 필수이고 선택인지는 모듈 개발자가 결정하는 것이 아니라 Terraform Provider의 리소스 명세와 AWS API의 요구사항에 따라 결정된다.

### 2.3. 모듈이 지원하는 설정 범위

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

### 2.4. 모듈에서 지원하지 않는 설정을 추가하려면?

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

### 2.5. 핵심 정리

- Provider는 해당 리소스가 지원하는 전체 설정 항목을 정의한다.
- 모듈 내부의 `main.tf`는 그중 프로젝트에 필요한 설정 항목을 구현한다.
- 필수 설정 항목은 반드시 충족되어야 하지만, 선택 설정 항목은 생략할 수 있다.
- 모듈 내부에서 고정값으로 관리할 설정과 외부에서 전달받을 설정을 구분하여 설계한다.
- 모듈에서 지원하지 않는 설정을 제어하려면 모듈 코드를 수정하거나 확장해야 한다.

결국 모듈화는 단순히 리소스 생성 코드를 분리하는 것이 아니라, 해당 리소스의 설정 범위와 외부에서 제어할 수 있는 범위를 정의하고 이를 재사용할 수 있도록 만드는 것이다.

**참고 공식 문서**

- [Terraform AWS Provider - EC2 Instance](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance)

## 3. 동일한 모듈로 여러 대의 서버를 생성하는 방법

모듈을 한 번 호출한다고 반드시 리소스가 하나만 생성되는 것은 아니다.

모듈 내부에서 `count` 또는 `for_each` 등의 반복 생성 기능을 사용하면 하나의 모듈 호출로 여러 리소스를 생성할 수 있다.

- `count`: 지정한 숫자만큼 리소스를 반복 생성한다.
- `for_each`: Map 또는 Set의 각 항목을 기준으로 리소스를 반복 생성한다.

### 3.1. 동일한 사양의 서버를 여러 대 생성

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

### 3.2. 서로 다른 사양의 서버를 여러 대 생성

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

### 3.3. 생성된 여러 서버의 ID 반환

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

### 3.4. 두 방식의 차이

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

## 4. 설정을 변경할 때 어느 파일을 수정해야 하는가?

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

### 4.1. 기존 설정값을 변경하는 경우

예를 들어 WAS 포트를 8080에서 8081로 변경하려면 `terraform.tfvars`만 수정하면 된다.

```hcl
was = {
  service_port = 8081
  # 나머지 설정 생략
}
```

루트 `main.tf`에서 이미 이 값을 WAS 부팅 스크립트, 내부 ALB 타깃 포트, 보안 그룹 허용 포트에 전달하도록 구성했기 때문이다.

### 4.2. 새로운 설정 항목을 추가하는 경우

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

빠른 배포 및 검증 절차는 [프로젝트 README](../README.md), 모듈의 입력과 출력 연결 방식은 [Terraform 모듈 구조](./terraform-modules.md)를 참고한다.
