# AWS 3-Tier Terraform 실습

Terraform으로 AWS에 **Nginx WEB, Python WAS, RDS MySQL**을 배포하는 실습이다. 예제는 서울 리전의 두 가용 영역에 WEB과 WAS를 각각 1대씩 배치한다. Route 53과 ACM으로 HTTPS 접속을 구성하고, CloudWatch에서 EC2 로그·지표와 RDS MySQL 로그를 확인한다.

## 아키텍처와 요청 흐름

![AWS 3-Tier 구성도. 외부 ALB에서 WEB, 내부 ALB, WAS, RDS로 이어지는 요청 경로와 CloudWatch 수집 구조. WEB·WAS는 CloudWatch Agent로 로그와 지표를 보내고 RDS는 general, error, audit 로그를 CloudWatch Logs로 직접 보낸다.](./docs/aws-three-tier-architecture.png)

아래 포트는 [예제 변수 파일](./terraform.tfvars.example) 기준이다. Route 53의 A Alias가 서비스 도메인을 외부 ALB로 연결한다. 외부 ALB는 ACM 인증서로 HTTPS 요청을 받고, `waf.enabled`가 `true`이면 WAF Web ACL을 적용한다.

```text
사용자 ── HTTPS 443 ──▶ 외부 ALB ── HTTP 80 ──▶ WEB 2대 (Nginx)
                                                 ├─ /, /health → WEB에서 응답
                                                 └─ /api ── HTTP 80 ──▶ 내부 ALB
                                                                          │ HTTP 8080
                                                                          ▼
                                                                    WAS 2대 (Python)
                                                                          │ MySQL 3306
                                                                          ▼
                                                                       RDS MySQL
```

WEB과 WAS는 프라이빗 서브넷에 배치된다. 예제에서는 NAT 게이트웨이 1개를 공유해 패키지를 내려받고 AWS API에 접속한다. 보안 그룹은 지정한 공인 IPv4 CIDR에서 외부 ALB로 들어오는 요청과 계층 간 서비스 포트를 허용한다. WAS는 인스턴스 역할로 Secrets Manager의 RDS 접속 정보를 읽고, 내부 ALB는 WAS의 `/health`에 요청해 프로세스 상태를 확인한다.

## 빠른 배포 및 검증

Terraform 1.8 이상과 AWS 자격 증명을 준비하고, 이 README가 있는 `IAC/aws-three-tier-modular`에서 실행한다. `aws sts get-caller-identity`로 배포 계정을 확인한다. [Windows에서 AWS Terraform 환경 설정](../AWS-Terraform%20환경%20세팅/README.md)

1. `terraform.tfvars.example`을 `terraform.tfvars`로 복사한다. 계정 ID, AWS 리전·AZ, 접속할 PC의 공인 IPv4 CIDR을 실제 환경에 맞게 설정한다.
2. 공개 DNS가 위임된 Route 53 Public Hosted Zone을 `domain_name`에, 접속 주소로 쓸 이름을 `record_name`에 지정한다. HTTPS는 외부 ALB와 같은 리전에서 서비스 도메인을 포함하는 **발급 완료 ACM 인증서 ARN**을 넣는다. 같은 이름의 A Alias가 이미 있다면 `import` 블록으로 `aws_route53_record.public_alb`에 연결하고, 계획에서 Alias가 새 ALB를 가리키는지 확인한다. [배포와 Terraform 상태](./docs/terraform-state.md#배포할-때-상태를-사용하는-방법)
3. 초기화와 검증을 실행하고 배포 계획을 저장한다.

   ```powershell
   terraform init
   terraform validate
   terraform plan -out=tfplan
   ```

4. 계획에서 생성·변경·삭제 대상을 검토하고 `terraform apply tfplan`으로 적용한다. 접속을 허용한 PC에서 아래 두 URL을 확인한다.

   ```powershell
   curl.exe -i (terraform output -raw web_url)
   curl.exe -i (terraform output -raw api_url)
   ```

   `web_url`은 Nginx가 응답한 WEB 호스트를 보여준다. `api_url`은 WAS에서 RDS까지 연결해 `SELECT 1`을 실행하며, 성공하면 **HTTP 200과 `"db": "ok"`**를 반환한다.

## CloudWatch에서 확인하기

WEB과 WAS는 최초 부팅 시 CloudWatch Agent를 설치한다. [`monitoring.tf`](./monitoring.tf)에서 수집할 로그와 지표를 정의하고, [`iam.tf`](./iam.tf)에서 각 EC2 역할에 전송 권한을 부여한다.

| CloudWatch 위치 | 확인할 항목 |
| --- | --- |
| Logs → `/<project_name>/web` | Nginx 접근·오류 로그, 부팅·시스템·감사 로그 |
| Logs → `/<project_name>/was` | Python 앱 로그, 부팅·시스템·감사 로그 |
| Logs → `/aws/rds/instance/<DB 식별자>/<로그 유형>` | RDS MySQL `error`, `general`, `audit` 로그 |
| Metrics → `CWAgent` | EC2별 메모리와 루트 파일시스템 사용률 |

EC2 로그 스트림 이름은 `<인스턴스 ID>/<로그 종류>` 형식이다. WEB·WAS 로그는 **14일간** 보관하고 메모리·디스크 지표는 **60초 간격**으로 수집한다. [수집 파일 경로와 Agent 점검 방법](./templates/README.md#8-cloudwatch-로그-및-지표)

RDS는 `rds.cloudwatch_log_exports`에 지정한 로그를 CloudWatch로 직접 보낸다. 예제는 세 유형을 모두 선택한다. [RDS 로그별 수집 범위와 확인 방법](./modules/rds/README.md#42-rds-로그를-cloudwatch로-전송)

## 실습 정리

`terraform plan -destroy`로 삭제 대상을 확인한 뒤 `terraform destroy`를 실행한다. 기존 DNS 레코드를 가져왔다면 삭제 계획에 그 레코드가 포함되는지 확인한다. 예제는 RDS 최종 스냅샷을 생략한다. Terraform이 만든 WEB·WAS 로그 그룹은 삭제 계획에 포함되며, RDS가 자동으로 만든 로그 그룹의 보존 기간과 삭제는 CloudWatch에서 관리한다.

## 상세 문서

- [Terraform 모듈 구조와 값 전달](./docs/terraform-modules.md) — 루트·하위 모듈 구조, 변수, 출력값
- [AWS 3-Tier 아키텍처](./docs/architecture.md) — 리소스 간 의존성, WAS 부팅, Route 53과 WAF 연결
- [Terraform 설정 가이드](./docs/configuration.md) — 입력값, 기본값, 인스턴스 증설, 설정별 수정 위치
- [Terraform 상태 파일 이해하기](./docs/terraform-state.md) — `terraform.tfstate`의 역할, 조회 방법, 백업과 Git 관리
- [WEB·WAS 부팅 템플릿](./templates/README.md) — 최초 부팅, CloudWatch Agent 설치와 수집 설정

## 모듈별 문서

- [Network](./modules/network/README.md)
- [Security](./modules/security/README.md)
- [Compute](./modules/compute/README.md)
- [ALB](./modules/alb/README.md)
- [RDS](./modules/rds/README.md)
- [WAF](./modules/waf/README.md)
