# AWS 3-Tier Terraform 실습

Terraform으로 AWS에 WEB, WAS, DB 계층을 구성한다. 루트 모듈은 `terraform.tfvars`에서 환경별 설정을 받아 네트워크, 보안 그룹, EC2, ALB, RDS 모듈을 연결한다.

## 요청 흐름

사용자는 Route 53에 등록된 서비스 도메인으로 외부 ALB에 접속한다. `waf.enabled`를 켜면 외부 ALB에 WAF Web ACL이 연결된다. WEB의 `/api` 요청은 다음 경로를 따라 RDS 연결을 확인한다.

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

## 빠른 배포 및 검증

Terraform 1.8 이상과 AWS 자격 증명을 준비한다. Windows에서 처음 설정한다면 [AWS Terraform 환경 설정](../AWS-Terraform%20환경%20세팅/README.md)을 참고한다.

1. 이 디렉터리에서 `terraform.tfvars.example`을 `terraform.tfvars`로 복사한다. AWS 계정 ID와 리전·AZ, 접속을 허용할 공인 IPv4 CIDR, 기존 Route 53 Public Hosted Zone의 이름(`domain_name`)과 생성할 레코드 이름(`record_name`)을 실제 값으로 바꾼다. HTTPS를 사용하려면 ALB와 같은 리전에서 서비스 도메인을 포함하는 ACM 인증서의 ARN을 지정한다.
2. `terraform init` → `terraform validate` → `terraform plan` 순서로 실행한다. 생성·변경될 리소스를 확인한 뒤 `terraform apply`를 실행한다.
3. 배포 후 `terraform output -raw web_url`로 표시된 주소에 접속해 WEB 응답을 확인한다. PowerShell에서 아래 명령을 실행해 HTTP 200과 응답 본문의 `"db": "ok"`를 확인한다. 이 요청은 WEB에서 WAS를 거쳐 RDS까지 연결되는지 확인한다.

   ```powershell
   curl.exe -i (terraform output -raw api_url)
   ```

## 상세 문서

- [Terraform 모듈 구조와 값 전달](./docs/terraform-modules.md) — 루트·하위 모듈 구조, 변수, 출력값
- [AWS 3-Tier 아키텍처](./docs/architecture.md) — 리소스 간 의존성, WAS 부팅, Route 53과 WAF 연결
- [Terraform 설정 가이드](./docs/configuration.md) — 입력값, 기본값, 인스턴스 증설, 설정별 수정 위치

## 모듈별 문서

- [Network](./modules/network/README.md)
- [Security](./modules/security/README.md)
- [Compute](./modules/compute/README.md)
- [ALB](./modules/alb/README.md)
- [RDS](./modules/rds/README.md)
- [WAF](./modules/waf/README.md)
- [WEB·WAS 부팅 템플릿](./templates/README.md)
