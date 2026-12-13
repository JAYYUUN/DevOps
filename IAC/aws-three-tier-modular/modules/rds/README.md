# AWS RDS 모듈

## 1. 개요

RDS 모듈은 AWS 3-Tier 아키텍처에서 데이터베이스 계층을 구성하는 모듈이다.

루트 모듈에서 DB 사양, 엔진 버전, 스토리지 용량, Subnet ID, Security Group ID 등의 설정값을 전달받아 MySQL 기반 RDS를 생성한다.

생성된 RDS의 접속 주소와 Secrets Manager의 Secret ARN은 루트 모듈로 반환되어 WAS의 데이터베이스 연결 설정에 사용된다.

### 주요 기능

- MySQL 기반 RDS 인스턴스 생성
- DB Subnet Group을 통한 데이터베이스 배치 영역 지정
- Security Group을 통한 데이터베이스 접근 제어
- Secrets Manager를 통한 관리자 비밀번호 자동 관리
- 스토리지 암호화
- Multi-AZ 고가용성 구성
- 자동 백업 및 삭제 보호 설정
- 선택한 MySQL 로그를 CloudWatch Logs로 전송

---

## 2. 디렉터리 구조

```text
modules/rds/
├── main.tf        # RDS 및 DB Subnet Group 생성
├── logging.tf     # 일반 로그 파라미터 그룹과 감사 로그 옵션 그룹
├── variables.tf   # 외부에서 전달받을 설정값 정의
├── outputs.tf     # 생성된 RDS 정보 반환
└── README.md
```

---

## 3. 전체 구성

```text
             WAS EC2
                |
                | TCP 3306
                |
         DB Security Group
                |
                v
+--------------------------------------+
| DB Subnet Group                      |
|                                      |
|   AZ-A               AZ-C            |
|   DB Subnet          DB Subnet       |
|   Primary DB         Standby DB      |
|       |                  |           |
|       +--- 동기식 복제 ---+           |
|                                      |
+--------------------------------------+
                |
                +-- Secrets Manager
                |
                +-- 자동 백업
```

RDS는 외부 인터넷에 직접 노출하지 않고 DB Subnet에 배치한다.

WAS는 Security Group에서 허용된 DB 포트를 통해 RDS에 접근한다.

위 구성은 Multi-AZ가 활성화된 경우이며, 비활성화하면 Single-AZ RDS 인스턴스로 생성된다.

---

## 4. 주요 입력 설정값

실제 RDS 설정값은 루트의 `terraform.tfvars`에서 관리한다.

### 4.1. RDS 설정 예시

```hcl
rds = {
  engine_version            = "8.4"
  instance_class            = "db.t4g.micro"
  db_name                   = "lab"
  username                  = "admin"
  port                      = 3306
  allocated_storage_gib     = 20
  multi_az                  = false
  backup_retention_days     = 7
  cloudwatch_log_exports    = ["error", "general", "audit"]
  deletion_protection       = false
  skip_final_snapshot       = true
  final_snapshot_identifier = null
}
```

| 설정값 | 설명 |
|---|---|
| `engine_version` | MySQL 엔진 버전 |
| `instance_class` | RDS의 CPU 및 메모리 사양 |
| `db_name` | 최초 생성할 데이터베이스 이름 |
| `username` | 관리자 계정 이름 |
| `port` | 데이터베이스 접속 포트 |
| `allocated_storage_gib` | 스토리지 용량(GiB) |
| `multi_az` | Multi-AZ 활성화 여부 |
| `backup_retention_days` | 자동 백업 보관 기간 |
| `cloudwatch_log_exports` | CloudWatch에 전송할 MySQL 로그 유형. 생략하거나 `[]`를 지정하면 내보내기가 비활성화된다. |
| `deletion_protection` | RDS 삭제 보호 여부 |
| `skip_final_snapshot` | 삭제 시 최종 스냅샷 생략 여부 |
| `final_snapshot_identifier` | 최종 스냅샷 이름 |

### 4.2. RDS 로그를 CloudWatch로 전송

`cloudwatch_log_exports = ["error", "general", "audit"]`을 지정하면 RDS가 로그를 직접 전송한다. WEB·WAS의 CloudWatch Agent 설정과 별도로 RDS의 [`logging.tf`](./logging.tf)에서 로그별 조건을 설정한다.

| 로그 유형 | 확인할 내용 | Terraform이 적용하는 설정 |
| --- | --- | --- |
| `error` | MySQL 기동·종료와 엔진 오류 | 기존 MySQL 오류 로그를 CloudWatch로 내보내도록 지정 |
| `general` | DB 연결과 실행한 SQL 문 | 파라미터 그룹에서 `general_log = 1`, `log_output = FILE` 설정 |
| `audit` | 접속 성공·실패와 스키마·권한 변경 | 옵션 그룹에 `MARIADB_AUDIT_PLUGIN`을 붙이고 `CONNECT,QUERY_DDL,QUERY_DCL` 선택 |

실습 배포 후 `/api`를 호출하면 WAS가 실행한 `SELECT 1`을 `general` 로그에서 확인할 수 있다. 로그 유형별 그룹 이름은 `/aws/rds/instance/<DB 식별자>/<로그 유형>`이다. 콘솔에서 **CloudWatch → 로그 그룹**으로 이동해 DB 식별자로 찾는다. [RDS MySQL 로그 내보내기](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_LogAccess.MySQLDB.PublishtoCloudWatchLogs.html) · [MySQL 감사 플러그인](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.MySQL.Options.AuditPlugin.html)

`general`은 SQL 문을 기록한다. 별도 보존 정책을 적용하기 전에는 RDS가 자동 생성한 그룹의 로그가 무기한 보관된다. RDS를 삭제한 뒤에도 해당 로그 그룹의 보존 기간과 삭제는 CloudWatch에서 관리한다. 기존 DB에 파라미터 그룹을 처음 연결할 때는 적용을 완료하기 위해 재부팅이 필요할 수 있다. [CloudWatch Logs 보존 기간](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)

---

## 5. RDS 리소스 생성 과정

### 5.1. DB Subnet Group 생성

```hcl
resource "aws_db_subnet_group" "this" {
  name_prefix = "${var.name}-"
  subnet_ids  = var.subnet_ids
}
```

DB Subnet Group은 RDS가 배치될 수 있는 Subnet들을 묶어 관리하는 리소스이다.

Network 모듈에서 생성한 AZ별 DB Subnet ID를 전달받아 구성한다.

```text
Network 모듈
    |
    +-- AZ-A DB Subnet ID
    +-- AZ-C DB Subnet ID
                |
                v
        DB Subnet Group
                |
                v
               RDS
```

DB Subnet Group에 여러 AZ의 Subnet을 포함하더라도 Multi-AZ가 자동으로 활성화되는 것은 아니다.

실제 Multi-AZ 구성 여부는 `multi_az` 설정값에 의해 결정된다.

### 5.2. RDS 인스턴스 생성

```hcl
resource "aws_db_instance" "this" {
  engine         = "mysql"
  engine_version = var.settings.engine_version
  instance_class = var.settings.instance_class

  db_name  = var.settings.db_name
  username = var.settings.username
  port     = var.settings.port

  # 나머지 설정 생략
}
```

RDS의 엔진 종류는 모듈 내부에서 MySQL로 고정한다.

엔진 버전, 인스턴스 사양, 데이터베이스 이름, 관리자 계정, 포트는 외부에서 전달받는다.

따라서 MySQL 버전이나 RDS 사양을 변경할 때 모듈의 생성 코드를 수정할 필요가 없다.

### 5.3. 네트워크 및 접근 제어

```hcl
db_subnet_group_name   = aws_db_subnet_group.this.name
vpc_security_group_ids = [var.security_group_id]
publicly_accessible    = false
```

| 설정 | 역할 |
|---|---|
| `db_subnet_group_name` | RDS가 배치될 Subnet Group 지정 |
| `vpc_security_group_ids` | RDS에 적용할 Security Group 지정 |
| `publicly_accessible` | RDS의 공인 접근 가능 여부 설정 |

Network 모듈에서 생성한 DB Subnet Group과 Security 모듈에서 생성한 DB Security Group을 기반으로 RDS의 네트워크 환경을 구성한다.

실제 DB Subnet Group은 RDS 모듈에서 생성하며, Network 모듈에서는 그 구성에 필요한 Subnet ID를 반환한다.

```text
Network 모듈  ---- DB Subnet ID --------+
                                       |
                                       v
                                   RDS 모듈
                                       ^
                                       |
Security 모듈 ---- DB Security Group --+
```

Security Group에서는 WAS Security Group으로부터의 DB 포트 접근만 허용한다.

---

## 6. Secrets Manager를 통한 비밀번호 관리

```hcl
manage_master_user_password = true
```

해당 설정을 활성화하면 AWS RDS가 관리자 비밀번호를 자동 생성하고 Secrets Manager에 저장하여 관리한다.

따라서 Terraform 코드나 `terraform.tfvars`에 DB 관리자 비밀번호를 직접 입력할 필요가 없다.

### 6.1. WAS에서 인증 정보를 사용하는 과정

```text
RDS 생성
    |
    v
Secrets Manager에 관리자 인증 정보 저장
    |
    v
RDS 모듈의 outputs.tf에서 Secret ARN 반환
    |
    v
Root main.tf에서 WAS 설정에 Secret ARN 전달
    |
    v
WAS EC2가 IAM Role을 통해 Secrets Manager API 호출
    |
    v
DB 인증 정보 조회
    |
    v
RDS 접속
```

WAS가 Secrets Manager의 인증 정보를 조회하려면 다음 IAM 권한이 필요하다.

```text
secretsmanager:GetSecretValue
```

현재 프로젝트에서는 루트의 `iam.tf`에 해당 권한을 가진 IAM Role과 Instance Profile을 구성한다.

이를 WAS EC2에 연결하여 별도의 AWS Access Key 및 Secret Key 없이 인증 정보를 조회할 수 있도록 한다.

---

## 7. 스토리지 구성

```hcl
allocated_storage = var.settings.allocated_storage_gib
storage_type      = "gp3"
storage_encrypted = true
```

| 설정 | 설명 |
|---|---|
| `allocated_storage` | 데이터베이스 스토리지 용량 |
| `storage_type` | 범용 SSD인 gp3 사용 |
| `storage_encrypted` | 저장 데이터 암호화 활성화 |

스토리지 용량은 외부에서 전달받지만, 스토리지 유형과 암호화 여부는 모듈 내부에서 공통 설정으로 관리한다.

현재 모듈에서는 스토리지 자동 확장 설정은 별도로 구성하지 않는다.

---

## 8. Multi-AZ 고가용성 구성

```hcl
multi_az = var.settings.multi_az
```

### 8.1. Single-AZ 구성

```hcl
multi_az = false
```

```text
WAS ---- RDS Endpoint ---- Primary DB (AZ-A)
```

- 하나의 AZ에 DB 인스턴스 배치
- 상대적으로 낮은 비용
- 별도의 Multi-AZ Standby 인스턴스 없음

### 8.2. Multi-AZ 구성

```hcl
multi_az = true
```

```text
                    RDS Endpoint
                         |
                         v
Primary DB (AZ-A) <-- 동기식 복제 --> Standby DB (AZ-C)
```

- 서로 다른 AZ에 Primary 및 Standby DB 배치
- 동기식 복제를 통한 데이터 유지
- Primary DB 장애 시 자동 Failover
- Failover 이후에도 기존 RDS Endpoint 사용

현재 모듈은 `aws_db_instance`를 사용하므로 일반적인 RDS Multi-AZ DB 인스턴스 구성이다.

Standby DB는 장애 대응을 위한 인스턴스이며 읽기 요청 분산 용도로 사용되지 않는다.

### 8.3. 구성 방식 비교

| 구분 | Single-AZ | Multi-AZ |
|---|---|---|
| DB 구성 | Primary | Primary + Standby |
| AZ 장애 대응 | 제한적 | 자동 Failover |
| 데이터 복제 | Multi-AZ 복제 없음 | 동기식 복제 |
| 읽기 부하 분산 | 불가능 | 불가능 |
| 비용 | 상대적으로 낮음 | 상대적으로 높음 |

---

## 9. 자동 백업 및 삭제 보호

### 9.1. 자동 백업

```hcl
backup_retention_period = var.settings.backup_retention_days
```

자동 백업의 보관 기간을 일 단위로 지정한다.

예를 들어 7로 설정하면 자동 백업을 7일 동안 보관하며, 보관 기간 내 복구 가능한 시점으로 Point-in-Time Recovery를 수행할 수 있다.

0으로 설정하면 자동 백업을 비활성화한다.

### 9.2. 삭제 보호

```hcl
deletion_protection = var.settings.deletion_protection
```

`true`로 설정하면 실수로 RDS가 삭제되는 것을 방지한다.

삭제 보호가 활성화된 상태에서는 `terraform destroy`를 실행하더라도 RDS를 바로 삭제할 수 없다.

### 9.3. 최종 스냅샷

```hcl
skip_final_snapshot = var.settings.skip_final_snapshot

final_snapshot_identifier = (
  var.settings.skip_final_snapshot
  ? null
  : var.settings.final_snapshot_identifier
)
```

RDS를 삭제할 때 최종 스냅샷을 생성할지 결정한다.

| 설정값 | 동작 |
|---|---|
| `skip_final_snapshot = true` | 최종 스냅샷 없이 RDS 삭제 |
| `skip_final_snapshot = false` | 최종 스냅샷 생성 후 RDS 삭제 |

최종 스냅샷을 생성하는 경우 `final_snapshot_identifier`를 지정해야 한다.

운영 환경에서는 데이터 손실 방지를 위해 삭제 보호를 활성화하고 최종 스냅샷을 생성하도록 구성하는 것이 좋다.

---

## 10. 생성된 리소스 정보 반환

RDS 모듈에서 생성한 데이터베이스 정보는 `outputs.tf`를 통해 루트 모듈로 반환한다.

주요 반환값은 다음과 같다.

| 반환값 | 사용 목적 |
|---|---|
| `host` | WAS에서 접속할 RDS 주소 |
| `secret_arn` | Secrets Manager 인증 정보 조회 |

루트 `main.tf`에서는 해당 반환값을 WAS의 부팅 스크립트에 전달한다.

```hcl
user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
  db_host    = module.rds.host
  db_port    = var.rds.port
  db_name    = var.rds.db_name
  secret_arn = module.rds.secret_arn

  # 나머지 설정 생략
})
```

WAS의 초기 구성 과정에서 RDS 접속 주소와 Secrets Manager 정보를 사용하도록 구성한다.

---

## 11. 전체 리소스 생성 및 연결 흐름

```text
terraform.tfvars
        |
        v
Root variables.tf
        |
        v
Root main.tf
        |
        +-- Network 모듈에서 DB Subnet ID 전달
        |
        +-- Security 모듈에서 DB Security Group ID 전달
        |
        +-- RDS 설정값 전달
        |
        v
modules/rds/variables.tf
        |
        v
modules/rds/main.tf
        |
        +-- DB Subnet Group 생성
        |
        +-- RDS 인스턴스 생성
        |
        +-- Secrets Manager 비밀번호 관리 활성화
        |
        +-- 스토리지 암호화
        |
        +-- Multi-AZ 및 자동 백업 설정
        |
        v
modules/rds/outputs.tf
        |
        | RDS Host, Secret ARN 반환
        v
Root main.tf
        |
        +-- WAS 모듈에 DB 접속 정보 전달
        |
        +-- IAM 정책에서 Secret ARN 참조
```

Terraform은 리소스 간 참조 관계를 기반으로 의존성을 파악하고 필요한 리소스를 생성한다.

---

## 12. 설정 변경 및 확장

| 변경 목적 | 수정 대상 |
|---|---|
| MySQL 버전 변경 | `terraform.tfvars` |
| RDS CPU 및 메모리 사양 변경 | `terraform.tfvars` |
| 스토리지 용량 변경 | `terraform.tfvars` |
| Multi-AZ 활성화 | `terraform.tfvars` |
| 자동 백업 보관 기간 변경 | `terraform.tfvars` |
| 삭제 보호 설정 변경 | `terraform.tfvars` |
| 스토리지 유형 변경 | RDS 모듈의 `main.tf` |
| 스토리지 자동 확장 추가 | RDS 모듈의 `main.tf`, 필요 시 입력 변수 추가 |
| DB 접근 허용 정책 변경 | Security 모듈 |
| DB 인증 정보 조회 권한 변경 | 루트 `iam.tf` |

현재 모듈에서 외부 입력값으로 지원하는 설정은 `terraform.tfvars`를 수정하여 변경할 수 있다.

지원하지 않는 설정을 추가하려면 RDS 모듈의 리소스 생성 코드 및 필요한 입력 변수를 추가해야 한다.

단, 엔진 버전, 인스턴스 사양 등의 변경은 서비스 중단을 유발할 수 있으며 일부 설정은 리소스 재생성이 필요할 수 있다.

반드시 `terraform plan`을 통해 변경 내용을 확인한 후 적용한다.

---

## 13. 핵심 정리

- Network 모듈에서 생성한 DB Subnet을 기반으로 RDS 배치 환경을 구성한다.
- Security 모듈에서 생성한 Security Group을 통해 DB 접근을 제어한다.
- Secrets Manager와 IAM Role을 통해 WAS가 DB 인증 정보를 조회한다.
- Multi-AZ, 인스턴스 사양, 스토리지 용량, 백업 정책은 외부 설정값으로 관리한다.
- 스토리지 암호화와 외부 직접 접근 차단은 모듈 내부의 공통 설정으로 적용한다.
- 생성된 RDS 접속 정보와 Secret ARN은 다른 모듈에서 재사용한다.

## 14. 참고 공식 문서

- [Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Welcome.html)
- [RDS Multi-AZ](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.html)
- [RDS Secrets Manager 연동](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)
- [RDS 자동 백업](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.html)
- [Terraform aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_instance)
- [Terraform aws_db_subnet_group](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/db_subnet_group)
