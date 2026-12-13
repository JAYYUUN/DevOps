# EC2 부팅 템플릿

## 1. 개요

`templates/` 디렉터리는 Terraform으로 EC2를 생성한 후, 서버 내부의 소프트웨어 설치 및 서비스 설정을 자동화하기 위한 파일을 관리한다.

Compute 모듈은 EC2의 사양, 서브넷, 보안 그룹 등 인프라를 구성하고, 템플릿은 생성된 EC2가 어떤 역할을 수행할지 정의한다.

WEB과 WAS는 동일한 Compute 모듈을 사용하지만, 서로 다른 템플릿을 `user_data`로 전달하여 서버 내부 환경을 다르게 구성한다.

두 계층은 공통 부팅 템플릿에서 CloudWatch Agent를 설치한다. Agent는 서버 내부 로그, 메모리 사용률, 루트 파일시스템 사용률을 CloudWatch에 전송한다.

## 2. 디렉터리 구조

```text
templates/
├── README.md
├── app.py
├── cloudwatch-agent.sh.tftpl
├── web.sh.tftpl
└── was.sh.tftpl
```

| 파일 | 역할 |
| --- | --- |
| `app.py` | WAS 헬스체크와 RDS 연결을 확인하는 `/api`를 제공하는 Python 앱 |
| `cloudwatch-agent.sh.tftpl` | CloudWatch Agent, rsyslog, auditd를 설치하고 계층별 수집 설정을 적용하는 공통 스크립트 |
| `web.sh.tftpl` | Nginx를 설치하고 로그 경로와 내부 ALB 프록시를 설정하는 WEB 부팅 스크립트 |
| `was.sh.tftpl` | MySQL 클라이언트와 RDS CA 번들을 준비하고 Python 앱과 로그 순환을 설정하는 WAS 부팅 스크립트 |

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
    listen_port      = var.web.service_port
    health_path      = var.public_alb.health_check_path
    upstream_host    = module.internal_alb.dns_name
    upstream_port    = var.internal_alb.listener_port
    cloudwatch_setup = local.cloudwatch_setup.web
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
| `cloudwatch_setup` | `local.cloudwatch_setup.web` | WEB의 CloudWatch Agent 설치·수집 설정 |

내부 ALB의 DNS 주소는 ALB 모듈에서 반환한 값을 사용한다.

이 값을 Nginx 설정에 삽입하여 WEB에서 내부 ALB를 거쳐 WAS로 요청을 전달할 수 있도록 구성한다.

### 4.2. WAS 템플릿

```hcl
# 파일 위치: ./main.tf

module "was" {
  source = "./modules/compute"

  user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
    region           = var.aws_region
    listen_port      = var.was.service_port
    health_path      = var.internal_alb.health_check_path
    db_host          = module.rds.host
    db_port          = var.rds.port
    db_name          = var.rds.db_name
    secret_arn       = module.rds.secret_arn
    app              = file("${path.module}/templates/app.py")
    cloudwatch_setup = local.cloudwatch_setup.was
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
| `cloudwatch_setup` | `local.cloudwatch_setup.was` | WAS의 CloudWatch Agent 설치·수집 설정 |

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
              │                   │
              └── CloudWatch Agent ──┘
                        │
                        ▼
              로그와 사용자 정의 지표 전송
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
| 이 프로젝트에서 기존 EC2의 `user_data` 변경 | Terraform이 EC2를 교체하고 새 인스턴스의 최초 부팅 시 실행 |

Compute 모듈은 `user_data_replace_on_change = true`를 사용한다. 배포된 환경에서 템플릿을 수정할 때는 적용 전에 `terraform plan`에서 교체 대상을 확인한다.

스크립트 실행 결과는 EC2 내부에서 다음 명령어로 확인할 수 있다.

```bash
sudo cat /var/log/cloud-init-output.log
```

cloud-init의 실행 상태는 다음과 같이 확인한다.

```bash
sudo cloud-init status --long
```

## 8. CloudWatch 로그 및 지표

[`monitoring.tf`](../monitoring.tf)는 수집 경로, 로그 그룹 이름, Agent 설정을 정의한다. [`iam.tf`](../iam.tf)는 WEB의 인스턴스 역할을 만들고, WEB과 WAS 역할 모두에 `CloudWatchAgentServerPolicy`를 연결한다. 공통 템플릿은 Terraform이 만든 JSON을 `/opt/aws/amazon-cloudwatch-agent/etc/three-tier.json`에 쓰고 Agent를 시작한다. Agent 설정이 실패하면 부팅 로그에 오류를 남기고 WEB·WAS 초기화를 계속한다.

| 대상 | 수집 경로 | 내용 |
| --- | --- | --- |
| WEB·WAS | `/var/log/cloud-init-output.log` | 패키지 설치, 서비스 구성과 부팅 스크립트 결과 |
| WEB·WAS | `/var/log/messages` | rsyslog가 파일로 기록한 시스템 메시지 |
| WEB·WAS | `/var/log/audit/audit.log` | auditd가 기록한 Linux 감사 이벤트 |
| WEB | `/var/log/nginx/access.log` | 요청 경로, 응답 상태 등 Nginx 접근 로그 |
| WEB | `/var/log/nginx/error.log` | Nginx 설정·프록시 처리 중 발생한 경고와 오류 |
| WAS | `/var/log/three-tier-was/app.log` | Python 앱의 요청 로그와 DB 확인 오류 유형 |

Amazon Linux 2023은 기본 시스템 로그를 systemd 저널에 기록한다. 공통 템플릿에서 rsyslog를 추가해 `/var/log/messages`도 사용한다. 감사 로그의 이벤트 범위는 OS의 auditd 설정에 따른다. [Amazon Linux 2023 시스템 로그](https://docs.aws.amazon.com/linux/al2023/ug/journald.html)

- CloudWatch Logs에서 `/<project_name>/web`, `/<project_name>/was` 그룹을 열고 `<instance_id>/<로그 종류>` 스트림을 확인한다. 로그 그룹의 보존 기간은 14일이다. `terraform destroy`로 그룹을 삭제하면 해당 그룹의 로그도 삭제된다.
- CloudWatch Metrics의 `CWAgent`에서는 인스턴스별 `mem_used_percent`와 루트 파일시스템의 `disk_used_percent`를 60초 간격으로 수집한다. EC2 CPU와 ALB 지표는 해당 AWS 서비스의 기본 네임스페이스에서 확인한다. [CloudWatch Agent 설정](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/CloudWatch-Agent-Configuration-File-Details.html)
- WAS 앱 로그는 서버에서 일 단위로 순환하며 순환 파일을 최대 7개 보관한다.

로그 스트림에 데이터가 나타나지 않으면 해당 EC2에서 서비스와 초기화 로그를 확인한다.

```bash
sudo systemctl status amazon-cloudwatch-agent rsyslog auditd
sudo tail /var/log/cloud-init-output.log
sudo tail /opt/aws/amazon-cloudwatch-agent/logs/amazon-cloudwatch-agent.log
```

## 9. 핵심 정리

| 구분 | modules/compute/ | templates/ |
| --- | --- | --- |
| 목적 | EC2 인프라 생성 | EC2 내부 환경 구성 |
| 주요 설정 | AMI, 사양, 서브넷, 보안 그룹, 디스크 | 패키지 설치, 애플리케이션 실행, 프록시 설정 |
| 실행 주체 | Terraform 및 AWS API | EC2 내부의 cloud-init |
| 실행 시점 | terraform apply | EC2 최초 부팅 |

WEB과 WAS는 동일한 Compute 모듈을 사용하여 EC2를 생성하지만, 각각 다른 템플릿을 `user_data`로 전달하여 서로 다른 역할을 수행하도록 구성한다.

결국 Compute 모듈은 서버를 생성하는 방식을 정의하고, 템플릿은 생성된 서버 내부에서 어떤 서비스를 구성하고 실행할지 정의한다.
