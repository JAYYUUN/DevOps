# AWS Compute 모듈

## 1. 개요

Compute 모듈은 AWS 3-Tier 아키텍처에서 WEB 및 WAS 서버로 사용할 EC2 인스턴스를 생성하는 모듈이다.

WEB과 WAS의 EC2 생성 로직을 별도로 구현하지 않고, 동일한 모듈에 서로 다른 설정값을 전달하여 재사용한다.

루트 모듈에서 AMI, 인스턴스 사양, AZ별 Subnet ID, 서버 수량, Security Group ID, 초기 구성 스크립트 등을 전달받아 EC2를 생성한다.

### 주요 기능

- AZ별 EC2 인스턴스 반복 생성
- WEB/WAS 서버별 사양 및 수량 설정
- Private Subnet에 EC2 배치
- Security Group 연결
- IAM Instance Profile 연결
- User Data를 통한 서버 초기 환경 구성
- IMDSv2 사용 강제
- EBS 스토리지 용량 설정 및 암호화
- 생성된 EC2 인스턴스 정보 반환

---

## 2. 디렉터리 구조

```text
modules/compute/
├── main.tf        # EC2 인스턴스 생성 및 설정
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 EC2 인스턴스 정보 반환
└── README.md
```

---

## 3. 전체 구성

```text
                Compute 모듈
                     |
          +----------+----------+
          |                     |
     module.web           module.was
          |                     |
    +-----+-----+         +-----+-----+
    |           |         |           |
 WEB AZ-A    WEB AZ-C   WAS AZ-A    WAS AZ-C
```

루트 main.tf에서 동일한 Compute 모듈을 두 번 호출하여 WEB과 WAS 서버를 각각 생성한다.

서버의 역할은 Compute 모듈 내부에서 결정하는 것이 아니라, 루트 모듈에서 전달하는 설정값과 User Data 스크립트에 의해 결정된다.

---

## 4. 주요 입력 설정값

| 입력 변수 | 설명 |
|---|---|
| `name` | EC2 이름에 사용할 접두사 |
| `subnets_by_az` | AZ별 EC2 배치 대상 Subnet ID |
| `instances_per_az` | AZ당 생성할 EC2 수량 |
| `ami_id` | EC2에 사용할 운영체제 이미지 ID |
| `instance_type` | EC2의 CPU 및 메모리 사양 |
| `security_group_id` | EC2에 연결할 Security Group ID |
| `iam_instance_profile` | EC2에 연결할 IAM Instance Profile |
| `user_data` | EC2 최초 부팅 시 실행할 스크립트 |
| `root_volume_size_gib` | 루트 EBS 볼륨 용량(GiB) |

### 4.1. 루트 terraform.tfvars 설정 예시

```hcl
web = {
  instances_per_az     = 1
  instance_type        = "t3.micro"
  root_volume_size_gib = 20
  service_port         = 80
  ami_id               = null
}

was = {
  instances_per_az     = 2
  instance_type        = "t3.small"
  root_volume_size_gib = 30
  service_port         = 8080
  ami_id               = null
}
```

2개의 AZ를 사용하는 경우 위 설정에 따라 다음과 같이 생성된다.

| 구분 | WEB | WAS |
|---|---|---|
| 인스턴스 사양 | t3.micro | t3.small |
| 루트 볼륨 용량 | 20GiB | 30GiB |
| AZ당 서버 수량 | 1대 | 2대 |
| 전체 서버 수량 | 2대 | 4대 |
| 서비스 포트 | 80 | 8080 |

서비스 포트는 Compute 모듈에서 직접 설정하는 것이 아니라, 루트에서 User Data 스크립트 및 Security 모듈 등에 전달하여 사용한다.

---

## 5. EC2 인스턴스 반복 생성 과정

### 5.1. locals — EC2 생성 목록 구성

```hcl
locals {
  instances = merge([
    for az, subnet_id in var.subnets_by_az : {
      for index in range(var.instances_per_az) :
      "${az}-${index + 1}" => subnet_id
    }
  ]...)
}
```

`locals.instances`는 실제 EC2를 생성하는 블록이 아니라, EC2를 어느 AZ에 몇 대씩 생성할지 결정하기 위한 목록을 구성하는 블록이다.

예를 들어 다음과 같은 값을 전달받는 경우,

```hcl
subnets_by_az = {
  ap-northeast-2a = "subnet-aaaa"
  ap-northeast-2c = "subnet-cccc"
}

instances_per_az = 2
```

반복문을 통해 다음과 같은 Map을 생성한다.

```hcl
instances = {
  "ap-northeast-2a-1" = "subnet-aaaa"
  "ap-northeast-2a-2" = "subnet-aaaa"
  "ap-northeast-2c-1" = "subnet-cccc"
  "ap-northeast-2c-2" = "subnet-cccc"
}
```

각 항목의 Key는 EC2를 구분하기 위한 식별자이고, Value는 해당 EC2가 배치될 Subnet ID이다.

### 5.2. for_each를 통한 EC2 생성

```hcl
resource "aws_instance" "this" {
  for_each = local.instances

  subnet_id = each.value

  tags = {
    Name = "${var.name}-${each.key}"
  }

  # 나머지 설정 생략
}
```

`for_each`는 `locals.instances`에 포함된 항목마다 EC2를 하나씩 생성한다.

| 항목 | 역할 |
|---|---|
| `each.key` | AZ와 인스턴스 번호를 조합한 식별자 |
| `each.value` | EC2가 배치될 Subnet ID |

`var.name`이 `three-tier-lab-was`인 경우 다음과 같은 EC2가 생성된다.

```text
three-tier-lab-was-ap-northeast-2a-1
three-tier-lab-was-ap-northeast-2a-2
three-tier-lab-was-ap-northeast-2c-1
three-tier-lab-was-ap-northeast-2c-2
```

즉, EC2 생성 수량은 다음과 같이 결정된다.

```text
전체 EC2 수량 = AZ 개수 × instances_per_az
```

별도의 EC2 리소스 블록을 추가하지 않고도 서버를 증설할 수 있다.

---

## 6. EC2 주요 설정

### 6.1. 운영체제 및 인스턴스 사양

```hcl
ami           = var.ami_id
instance_type = var.instance_type
```

AMI는 EC2에 설치할 운영체제 이미지를 지정하고, Instance Type은 CPU 및 메모리 사양을 결정한다.

두 설정 모두 외부에서 전달받도록 구성한다.

현재 프로젝트의 루트 main.tf에서는 AMI를 다음과 같이 결정한다.

```hcl
ami_id = var.was.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.was.ami_id
```

- AMI ID를 직접 지정하면 해당 AMI 사용
- AMI ID가 null이면 SSM Parameter에서 조회한 Amazon Linux 2023 AMI 사용

AMI를 조회하는 로직은 루트 모듈에서 처리하며, Compute 모듈은 최종적으로 결정된 AMI ID만 전달받는다.

### 6.2. 네트워크 및 접근 제어

```hcl
subnet_id                   = each.value
vpc_security_group_ids      = [var.security_group_id]
associate_public_ip_address = false
```

| 설정 | 역할 |
|---|---|
| `subnet_id` | EC2가 배치될 Subnet 지정 |
| `vpc_security_group_ids` | EC2에 적용할 접근 제어 정책 지정 |
| `associate_public_ip_address` | 공인 IPv4 자동 할당 여부 |

Network 모듈에서 생성한 Subnet과 Security 모듈에서 생성한 Security Group을 전달받아 EC2에 연결한다.

현재 프로젝트에서는 WEB과 WAS를 Private Subnet에 배치하고 공인 IP를 할당하지 않는다.

```text
Network 모듈  ---- Subnet ID -----------+
                                       |
                                       v
                                  Compute 모듈
                                       ^
                                       |
Security 모듈 ---- Security Group ID --+
```

외부 인터넷 통신이 필요한 경우 Network 모듈에서 구성한 NAT Gateway를 사용한다.

### 6.3. IAM Instance Profile 연결

```hcl
iam_instance_profile = var.iam_instance_profile
```

EC2에서 AWS API를 호출할 때 필요한 IAM Role을 Instance Profile을 통해 연결한다.

현재 프로젝트에서는 WAS가 Secrets Manager에서 RDS 인증 정보를 조회할 수 있도록 IAM Instance Profile을 전달한다.

```text
WAS EC2
    |
    v
IAM Instance Profile
    |
    v
IAM Role
    |
    v
IAM Policy
    |
    v
Secrets Manager API 호출
```

EC2 내부에 AWS Access Key와 Secret Key를 직접 저장하지 않고 임시 인증 정보를 사용하여 AWS API를 호출할 수 있다.

IAM Role 및 정책 자체는 Compute 모듈에서 생성하지 않고 루트 모듈에서 별도로 구성한다.

---

## 7. User Data를 통한 서버 초기 환경 구성

### 7.1. User Data의 역할

```hcl
user_data = var.user_data
```

User Data는 EC2 최초 부팅 시 실행할 초기 구성 스크립트이다.

현재 프로젝트에서는 루트의 templates 디렉터리에 WEB과 WAS의 초기 구성 스크립트를 각각 관리한다.

```text
templates/
├── web.sh.tftpl    # WEB 서버 초기 구성
├── was.sh.tftpl    # WAS 서버 초기 구성
└── app.py          # WAS 애플리케이션 코드
```

루트 main.tf의 `templatefile()` 함수에서 필요한 설정값을 스크립트에 삽입한 후, 완성된 스크립트를 Compute 모듈에 전달한다.

```text
templates/*.sh.tftpl
         |
         v
Root main.tf의 templatefile()
         |
         | 설정값이 삽입된 스크립트 전달
         v
Compute 모듈의 var.user_data
         |
         v
EC2의 user_data
         |
         v
EC2 최초 부팅 시 cloud-init을 통해 실행
```

Compute 모듈은 스크립트 내용을 직접 관리하지 않고 전달받은 스크립트를 EC2에 적용한다.

따라서 동일한 Compute 모듈을 사용하더라도 WEB과 WAS의 내부 환경을 서로 다르게 구성할 수 있다.

### 7.2. User Data 변경 시 EC2 교체

```hcl
user_data_replace_on_change = true
```

기본적으로 EC2의 User Data 스크립트는 최초 부팅 시 실행되며, 기존 EC2에서 스크립트만 변경한다고 자동으로 다시 실행되는 것은 아니다.

현재 모듈에서는 User Data 내용이 변경되면 기존 EC2를 교체하여 새로운 EC2가 생성되도록 설정한다.

| 상황 | EC2 교체 | User Data 실행 |
|---|---|---|
| 최초 terraform apply | 신규 생성 | 실행 |
| 변경 사항 없는 terraform apply | X | X |
| EC2 재부팅 | X | 일반적으로 실행하지 않음 |
| User Data 내용 변경 후 apply | O | 실행 |
| 서버 증설 | 추가 서버만 생성 | 추가 서버에서 실행 |

예를 들어 `templates/was.sh.tftpl`을 수정하여 최종 User Data 내용이 변경되면, 해당 WAS EC2는 재생성 대상이 된다.

단순히 기존 서버 내부에서 스크립트를 다시 실행하는 방식이 아니므로 서비스 중단 및 기존 서버 내부 데이터 손실에 주의해야 한다.

현재 모듈에는 EC2의 무중단 교체를 보장하는 별도의 배포 로직이 없다.

---

## 8. EC2 메타데이터 보안 설정

```hcl
metadata_options {
  http_tokens = "required"
}
```

EC2 Instance Metadata Service(IMDS)는 EC2 내부에서 인스턴스 정보 및 IAM Role의 임시 인증 정보 등을 조회할 수 있도록 제공하는 기능이다.

IMDSv2는 메타데이터 조회 시 토큰을 사용하도록 구성한 방식이다.

| 구분 | IMDSv1 | IMDSv2 |
|---|---|---|
| 토큰 사용 | 사용하지 않음 | 사용 |
| 메타데이터 접근 | 일반 HTTP 요청 | 토큰 발급 후 요청 |
| 보안 | 상대적으로 낮음 | 상대적으로 높음 |

`http_tokens = "required"`를 설정하면 IMDSv1 방식의 접근을 허용하지 않고 IMDSv2 사용을 강제한다.

이를 통해 일부 SSRF 공격 등을 통한 메타데이터 및 IAM 인증 정보 탈취 위험을 줄일 수 있다.

---

## 9. EBS 스토리지 구성

```hcl
root_block_device {
  volume_type = "gp3"
  volume_size = var.root_volume_size_gib
  encrypted   = true
}
```

EC2 운영체제가 설치되는 루트 EBS 볼륨의 설정을 정의한다.

| 설정 | 설명 |
|---|---|
| `volume_type` | 범용 SSD인 gp3 사용 |
| `volume_size` | 루트 볼륨 용량(GiB) |
| `encrypted` | EBS 저장 데이터 암호화 |

스토리지 유형과 암호화 여부는 모듈 내부에서 공통 설정으로 관리하고, 스토리지 용량은 외부에서 전달받는다.

예를 들어 루트 terraform.tfvars에서 다음과 같이 설정하면,

```hcl
web = {
  root_volume_size_gib = 20

  # 나머지 설정 생략
}

was = {
  root_volume_size_gib = 50

  # 나머지 설정 생략
}
```

WEB에는 20GiB, WAS에는 50GiB의 루트 EBS 볼륨이 각각 할당된다.

현재 모듈은 다음 기능을 별도로 구성하지 않는다.

- 추가 데이터용 EBS 볼륨
- EBS IOPS 및 Throughput 직접 지정
- EBS 스냅샷 자동 백업
- 스토리지 용량 자동 확장

---

## 10. WEB과 WAS에서 모듈 재사용

루트 main.tf에서 동일한 Compute 모듈을 호출하되 서로 다른 설정값을 전달한다.

### 10.1. WEB 모듈 호출

```hcl
module "web" {
  source = "./modules/compute"

  name                 = "${var.project_name}-web"
  subnets_by_az        = module.network.subnet_ids.web
  security_group_id    = module.security.security_group_ids.web
  instance_type        = var.web.instance_type
  instances_per_az     = var.web.instances_per_az
  root_volume_size_gib = var.web.root_volume_size_gib

  # AMI 및 User Data 설정 생략
}
```

### 10.2. WAS 모듈 호출

```hcl
module "was" {
  source = "./modules/compute"

  name                 = "${var.project_name}-was"
  subnets_by_az        = module.network.subnet_ids.was
  security_group_id    = module.security.security_group_ids.was
  instance_type        = var.was.instance_type
  instances_per_az     = var.was.instances_per_az
  root_volume_size_gib = var.was.root_volume_size_gib

  iam_instance_profile = aws_iam_instance_profile.was.name

  # AMI 및 User Data 설정 생략
}
```

### 10.3. WEB과 WAS 설정 비교

| 구분 | WEB | WAS |
|---|---|---|
| 사용 모듈 | modules/compute | modules/compute |
| Subnet | WEB Subnet | WAS Subnet |
| Security Group | WEB SG | WAS SG |
| 인스턴스 사양 | var.web.instance_type | var.was.instance_type |
| 서버 수량 | var.web.instances_per_az | var.was.instances_per_az |
| 스토리지 용량 | var.web.root_volume_size_gib | var.was.root_volume_size_gib |
| User Data | web.sh.tftpl | was.sh.tftpl |
| IAM Profile | 별도 지정하지 않음 | WAS용 IAM Profile |

EC2 생성 방식은 동일하지만 외부에서 전달하는 설정값을 다르게 구성하여 각 서버의 역할을 구분한다.

---

## 11. 생성된 EC2 정보 반환

Compute 모듈에서 생성한 EC2 인스턴스 ID는 outputs.tf를 통해 루트 모듈로 반환할 수 있다.

### 11.1. modules/compute/outputs.tf 구성 예시

```hcl
output "instance_ids" {
  value = {
    for key, instance in aws_instance.this :
    key => instance.id
  }
}
```

반환되는 값의 구조는 다음과 같다.

```hcl
instance_ids = {
  "ap-northeast-2a-1" = "i-xxxxxxxx"
  "ap-northeast-2c-1" = "i-yyyyyyyy"
}
```

EC2 ID만 반환하는 것이 아니라, 각 인스턴스를 구분할 수 있는 Key와 함께 Map 형태로 반환한다.

### 11.2. ALB Target Group 연결

루트 main.tf에서 Compute 모듈의 반환값을 ALB 모듈에 전달한다.

```hcl
# 외부 ALB에 WEB 인스턴스 ID 전달
target_ids = module.web.instance_ids

# 내부 ALB에 WAS 인스턴스 ID 전달
target_ids = module.was.instance_ids
```

ALB 모듈은 전달받은 인스턴스 ID를 기반으로 Target Group에 EC2를 등록한다.

```text
Compute 모듈
     |
     | EC2 Instance ID 반환
     v
Root main.tf
     |
     | target_ids로 전달
     v
ALB 모듈
     |
     v
Target Group에 EC2 등록
```

서버를 증설하면 반환되는 인스턴스 목록도 증가하므로 추가된 EC2를 Target Group에 등록할 수 있다.

---

## 12. 전체 리소스 생성 및 연결 흐름

```text
terraform.tfvars
        |
        v
Root variables.tf
        |
        v
Root main.tf
        |
        +-- Network 모듈에서 Subnet ID 전달
        |
        +-- Security 모듈에서 Security Group ID 전달
        |
        +-- AMI 및 인스턴스 사양 전달
        |
        +-- AZ별 서버 수량 전달
        |
        +-- IAM Instance Profile 전달
        |
        +-- templatefile()로 구성한 User Data 전달
        |
        v
modules/compute/variables.tf
        |
        v
modules/compute/main.tf
        |
        +-- locals.instances : EC2 생성 목록 구성
        |
        +-- for_each : EC2 반복 생성
        |
        +-- Subnet 및 Security Group 연결
        |
        +-- IAM Instance Profile 연결
        |
        +-- EBS 볼륨 생성 및 암호화
        |
        +-- IMDSv2 사용 설정
        |
        v
modules/compute/outputs.tf
        |
        | EC2 Instance ID 반환
        v
Root main.tf
        |
        v
ALB 모듈의 Target Group에 EC2 등록
```

EC2가 생성되어 부팅되면 cloud-init을 통해 User Data 스크립트가 실행된다.

Terraform은 리소스 간 참조 관계를 기반으로 생성 순서를 결정하며, 위 흐름은 전체 설정값과 리소스의 연결 관계를 설명하기 위한 것이다.

---

## 13. 서버 증설 및 설정 변경

### 13.1. 동일한 사양의 서버 증설

루트 terraform.tfvars에서 AZ당 생성할 서버 수량을 변경한다.

```hcl
was = {
  instances_per_az = 3

  # 나머지 설정 생략
}
```

2개의 AZ를 사용하는 경우 총 6대의 WAS 서버가 생성된다.

```text
AZ-A : WAS-1, WAS-2, WAS-3
AZ-C : WAS-1, WAS-2, WAS-3

전체 WAS : 6대
```

기존 EC2 생성 코드를 수정할 필요 없이 입력값만 변경하여 서버를 증설할 수 있다.

### 13.2. 서로 다른 사양의 서버 생성

현재 모듈에서는 하나의 모듈 호출에 포함된 모든 EC2가 동일한 설정값을 사용한다.

```hcl
instance_type = var.instance_type
```

따라서 동일한 모듈 호출 내에서 서버마다 CPU, 메모리, 스토리지 용량을 다르게 지정하는 기능은 지원하지 않는다.

서버별로 다른 사양이 필요하면 다음과 같은 방식으로 확장할 수 있다.

- Compute 모듈을 별도로 호출하여 서로 다른 설정값 전달
- 서버별 설정을 Map 형태로 전달하도록 모듈 확장

### 13.3. 설정 변경 위치

| 변경 목적 | 수정 대상 |
|---|---|
| EC2 사양 변경 | terraform.tfvars |
| AZ당 서버 수량 변경 | terraform.tfvars |
| AMI 변경 | terraform.tfvars |
| 루트 EBS 용량 변경 | terraform.tfvars |
| AZ 추가 | terraform.tfvars의 subnets |
| 초기 설치 스크립트 변경 | templates/ |
| Security Group 정책 변경 | Security 모듈 |
| IAM 권한 변경 | 루트 IAM 설정 |
| EBS 유형 변경 | Compute 모듈의 main.tf |
| 추가 EBS 볼륨 구성 | Compute 모듈의 main.tf |
| IMDS 보안 정책 변경 | Compute 모듈의 main.tf |
| User Data 변경 시 교체 정책 | Compute 모듈의 main.tf |

설정 변경에 따라 기존 EC2가 중지되거나 재생성될 수 있으므로 반드시 terraform plan을 통해 변경 사항을 확인한 후 적용한다.

---

## 14. 핵심 정리

- 동일한 Compute 모듈을 재사용하여 WEB과 WAS 서버를 생성한다.
- locals.instances에서 AZ별 EC2 생성 목록을 구성한다.
- for_each를 사용하여 EC2를 반복 생성한다.
- 인스턴스 사양, 수량, 스토리지 용량은 외부 설정값으로 관리한다.
- Network 및 Security 모듈에서 생성한 리소스를 EC2에 연결한다.
- User Data를 통해 WEB과 WAS의 초기 환경을 각각 구성한다.
- User Data 내용이 변경되면 EC2를 재생성한다.
- IMDSv2와 EBS 암호화를 공통 보안 설정으로 적용한다.
- 생성된 EC2 인스턴스 ID를 ALB 모듈에 전달하여 Target Group에 등록한다.

---

## 15. 참고 공식 문서

- [Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/concepts.html)
- [EC2 User Data](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)
- [EC2 Instance Metadata Service](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html)
- [EC2 IAM Role](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)
- [Amazon EBS](https://docs.aws.amazon.com/ebs/latest/userguide/what-is-ebs.html)
- [Terraform aws_instance](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance)
- [Terraform for_each](https://developer.hashicorp.com/terraform/language/meta-arguments/for_each)
- [Terraform templatefile](https://developer.hashicorp.com/terraform/language/functions/templatefile)
