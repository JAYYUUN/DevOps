# Terraform Templates

## 1. 개요

`templates/` 디렉터리는 Terraform으로 EC2를 생성한 후, 서버 내부의 소프트웨어 설치 및 서비스 설정을 자동화하기 위한 파일을 관리한다.

Compute 모듈은 EC2의 사양, 서브넷, 보안 그룹 등 인프라를 구성하고, 템플릿은 생성된 EC2가 어떤 역할을 수행할지 정의한다.

WEB과 WAS는 동일한 Compute 모듈을 사용하지만, 서로 다른 템플릿을 `user_data`로 전달하여 서버 내부 환경을 다르게 구성한다.

## 2. 디렉터리 구조

```text
templates/
├── README.md
├── app.py
├── web.sh.tftpl
└── was.sh.tftpl
```

| 파일 | 역할 |
| --- | --- |
| `app.py` | WAS에서 실행할 Python 애플리케이션 코드 |
| `web.sh.tftpl` | Nginx 설치 및 내부 ALB로 요청을 전달하는 프록시 설정 |
| `was.sh.tftpl` | 애플리케이션 설치 및 실행, RDS 접속 환경 구성 |

## 3. 템플릿 파일(.tftpl)이란?

`.tftpl`은 Terraform 템플릿 파일에 사용하는 확장자다.

일반적인 쉘 스크립트와 달리 Terraform에서 전달한 값을 스크립트 내부에 동적으로 삽입할 수 있다.

예를 들어 `was.sh.tftpl`에 다음과 같은 코드가 있다고 가정한다.

```bash
#!/bin/bash

export DB_HOST="${db_host}"
export DB_PORT="${db_port}"
export SERVICE_PORT="${listen_port}"
```

루트 `main.tf`에서 `templatefile()` 함수를 사용하여 해당 템플릿에 필요한 값을 전달한다.

```hcl
user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
  db_host     = module.rds.host
  db_port     = var.rds.port
  listen_port = var.was.service_port
})
```

Terraform은 전달받은 값을 템플릿에 삽입하여 다음과 같은 쉘 스크립트를 생성한다.

```bash
#!/bin/bash

export DB_HOST="example.rds.amazonaws.com"
export DB_PORT="3306"
export SERVICE_PORT="8080"
```

따라서 인프라를 배포할 때마다 달라지는 RDS 주소, ALB 주소, 서비스 포트 등을 쉘 스크립트에 직접 입력할 필요가 없다.

## 4. 루트 main.tf와 템플릿의 연결

루트 `main.tf`에서는 `templatefile()`을 통해 템플릿 파일을 읽고, 필요한 설정값을 삽입한 뒤 완성된 스크립트를 Compute 모듈에 `user_data`로 전달한다.

### 4.1. WEB 템플릿

```hcl
# 파일 위치: ./main.tf

module "web" {
  source = "./modules/compute"

  user_data = templatefile("${path.module}/templates/web.sh.tftpl", {
    listen_port   = var.web.service_port
    health_path   = var.public_alb.health_check_path
    upstream_host = module.internal_alb.dns_name
    upstream_port = var.internal_alb.listener_port
  })

  # 나머지 설정 생략
}
```

| 템플릿 변수 | 값을 가져오는 곳 | 용도 |
| --- | --- | --- |
| `listen_port` | `var.web.service_port` | Nginx 리스너 포트 |
| `health_path` | `var.public_alb.health_check_path` | 외부 ALB 헬스체크 경로 |
| `upstream_host` | `module.internal_alb.dns_name` | 요청을 전달할 내부 ALB 주소 |
| `upstream_port` | `var.internal_alb.listener_port` | 내부 ALB 리스너 포트 |

내부 ALB의 DNS 주소는 ALB 모듈에서 반환한 값을 사용한다.

이 값을 Nginx 설정에 삽입하여 WEB에서 내부 ALB를 거쳐 WAS로 요청을 전달할 수 있도록 구성한다.

### 4.2. WAS 템플릿

```hcl
# 파일 위치: ./main.tf

module "was" {
  source = "./modules/compute"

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

  # 나머지 설정 생략
}
```

| 템플릿 변수 | 값을 가져오는 곳 | 용도 |
| --- | --- | --- |
| `region` | `var.aws_region` | AWS 리전 |
| `listen_port` | `var.was.service_port` | 애플리케이션 서비스 포트 |
| `health_path` | `var.internal_alb.health_check_path` | 내부 ALB 헬스체크 경로 |
| `db_host` | `module.rds.host` | RDS 접속 주소 |
| `db_port` | `var.rds.port` | DB 접속 포트 |
| `db_name` | `var.rds.db_name` | 데이터베이스 이름 |
| `secret_arn` | `module.rds.secret_arn` | DB 인증 정보가 저장된 Secret의 ARN |
| `app` | `templates/app.py` | Python 애플리케이션 소스 코드 |

WAS는 `terraform.tfvars`에서 지정한 설정값뿐만 아니라 RDS 모듈에서 반환한 DB 접속 주소와 Secret ARN을 함께 전달받는다.

또한 `file()` 함수를 통해 `app.py`의 소스 코드 전체를 읽어 `app`이라는 이름으로 템플릿에 전달한다.

### 4.3. templatefile(), file(), path.module의 의미

| 구분 | 역할 |
| --- | --- |
| `templatefile()` | 파일을 읽고 전달받은 변수의 값을 삽입하여 문자열을 생성 |
| `file()` | 파일의 내용을 그대로 문자열로 읽어옴 |
| `path.module` | 해당 표현식이 작성된 Terraform 모듈의 디렉터리 경로 |

루트 `main.tf`에서 `${path.module}/templates/was.sh.tftpl`을 참조하면 루트 디렉터리의 `templates/was.sh.tftpl` 파일을 읽는다.

## 5. Compute 모듈로 스크립트를 전달하는 과정

루트 `main.tf`에서 완성한 스크립트는 Compute 모듈의 `user_data` 입력 변수로 전달된다.

```hcl
# 파일 위치: ./modules/compute/variables.tf
# 입력 변수 선언 예시

variable "user_data" {
  type = string
}
```

Compute 모듈의 `main.tf`에서는 전달받은 스크립트를 EC2의 `user_data` 속성에 적용한다.

```hcl
# 파일 위치: ./modules/compute/main.tf
# 리소스 생성 코드 예시

resource "aws_instance" "this" {
  user_data = var.user_data

  # 나머지 설정 생략
}
```

`user_data`는 EC2가 최초 부팅될 때 실행할 스크립트 등을 전달하는 기능이다.

Terraform이 직접 쉘 스크립트를 실행하는 것이 아니라, EC2 생성 시 스크립트를 전달하고 EC2 내부의 `cloud-init`이 실행한다.

## 6. 전체 실행 흐름

```text
terraform apply
      │
      ▼
루트 main.tf
      │
      ├── terraform.tfvars의 입력값 참조
      ├── 다른 모듈의 outputs 참조
      │
      ├── module "web"
      │     └── web.sh.tftpl에 설정값 삽입
      │
      └── module "was"
            ├── file()로 app.py 읽기
            └── was.sh.tftpl에 설정값과 app.py 삽입
                        │
                        ▼
              완성된 쉘 스크립트
                        │
                        │ user_data로 전달
                        ▼
              modules/compute/variables.tf
                  variable "user_data"
                        │
                        ▼
              modules/compute/main.tf
                  user_data = var.user_data
                        │
                        ▼
                    EC2 생성
                        │
                        ▼
              EC2 최초 부팅 (cloud-init)
                        │
              ┌─────────┴─────────┐
              ▼                   ▼
           WEB EC2             WAS EC2
         Nginx 설치          패키지 설치
         프록시 설정         DB 접속 설정
         서비스 실행         app.py 실행
```

## 7. 스크립트 실행 시점

기본적으로 `user_data` 스크립트는 EC2가 최초 부팅될 때 한 번 실행된다.

| 상황 | 스크립트 실행 여부 |
| --- | --- |
| `terraform init` | 실행되지 않음 |
| `terraform plan` | 실행되지 않음 |
| `terraform apply`로 EC2 신규 생성 | 최초 부팅 시 실행 |
| 변경 사항 없이 `terraform apply` 재실행 | 실행되지 않음 |
| EC2 재부팅 | 기본적으로 실행되지 않음 |
| EC2 삭제 후 재생성 | 최초 부팅 시 다시 실행 |
| 기존 EC2의 `user_data` 변경 | 기본적으로 재실행되지 않음 |

템플릿 파일을 수정하더라도 기존 EC2 내부의 설정이 자동으로 변경되는 것은 아니다.

기존 EC2에 변경된 스크립트를 적용하려면 별도의 설정 작업을 수행하거나 EC2를 재생성하는 방식 등을 검토해야 한다.

스크립트 실행 결과는 EC2 내부에서 다음 명령어로 확인할 수 있다.

```bash
sudo cat /var/log/cloud-init-output.log
```

cloud-init의 실행 상태는 다음과 같이 확인한다.

```bash
sudo cloud-init status --long
```

## 8. 핵심 정리

| 구분 | modules/compute/ | templates/ |
| --- | --- | --- |
| 목적 | EC2 인프라 생성 | EC2 내부 환경 구성 |
| 주요 설정 | AMI, 사양, 서브넷, 보안 그룹, 디스크 | 패키지 설치, 애플리케이션 실행, 프록시 설정 |
| 실행 주체 | Terraform 및 AWS API | EC2 내부의 cloud-init |
| 실행 시점 | terraform apply | EC2 최초 부팅 |

WEB과 WAS는 동일한 Compute 모듈을 사용하여 EC2를 생성하지만, 각각 다른 템플릿을 `user_data`로 전달하여 서로 다른 역할을 수행하도록 구성한다.

결국 Compute 모듈은 서버를 생성하는 방식을 정의하고, 템플릿은 생성된 서버 내부에서 어떤 서비스를 구성하고 실행할지 정의한다.
