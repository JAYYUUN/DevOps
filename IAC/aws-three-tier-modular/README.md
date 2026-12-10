# AWS 3 Tier Architecture · Terraform 모듈형 실습

서울 리전의 AZ 두 곳에 WEB과 WAS를 한 대씩 배치한다. Windows PowerShell과 기존 `terraform-lab` AWS 프로필을 기준으로 작성했다. 이 프로젝트는 자체 VPC와 리소스를 생성한다. 기존 실습 프로젝트를 배포한 상태라면 이 폴더는 별도의 Terraform state를 사용하므로 두 구성이 함께 생성될 수 있다. 기존 리소스를 유지하면서 전환하려면 별도로 state 주소와 리소스 이름을 맞춰야 한다.

```mermaid
flowchart TD
    pc["실습 PC"] --> front["외부 ALB"]
    front --> web["WEB 2대 · Nginx"]
    web --> inner["내부 ALB"]
    inner --> was["WAS 2대 · Python"]
    was --> db["RDS for MySQL"]
```

## 파일과 모듈

| 경로 | 담당 |
| --- | --- |
| `terraform.tfvars.example` | 대분류와 한 줄 주석이 포함된 설정 예시. `terraform.tfvars`로 복사해 사용 |
| `variables.tf`, `providers.tf` | 입력 타입과 검증, AWS 계정과 리전 및 기본 AMI 조회 |
| `main.tf`, `outputs.tf` | 설정값 전달, 모듈 출력 연결, 배포 결과 표시 |
| `iam.tf` | WAS가 해당 RDS의 관리형 Secret만 읽을 수 있도록 EC2 역할 설정 |
| `modules/network/` | VPC, 서브넷, IGW, NAT, 라우팅 |
| `modules/security/` | 외부 ALB, WEB, 내부 ALB, WAS, DB 사이의 접근 경로 |
| `modules/alb/` | 공통 ALB 모듈. 외부용과 내부용으로 각각 호출 |
| `modules/compute/` | 공통 EC2 모듈. WEB과 WAS에 각각 사용 |
| `modules/rds/` | 비공개 MySQL, DB 서브넷 그룹, Secrets Manager 관리형 비밀번호 |
| `templates/` | Nginx와 WAS의 초기 설치·설정 및 데모 WAS 코드 |

## 설정값이 반영되는 곳

| 한 번만 바꿀 값 | 함께 적용되는 곳 |
| --- | --- |
| `public_alb.listener_port` | 외부 ALB 리스너, 외부 ALB 보안 그룹, 접속 URL |
| `internal_alb.listener_port` | 내부 ALB 리스너, WEB에서 내부 ALB로 가는 보안 그룹 규칙, Nginx 프록시 목적지 |
| `web.service_port` | Nginx 리스닝 포트, 외부 ALB 타깃 포트, WEB 보안 그룹 규칙 |
| `was.service_port` | WAS 리스닝 포트, 내부 ALB 타깃 포트, WAS 보안 그룹 규칙 |
| `rds.port` | RDS 리스닝 포트, WAS의 MySQL 접속 포트, DB 보안 그룹 규칙 |
| 각 ALB의 `health_check_path` | ALB 헬스 체크 경로, 해당 WEB 또는 WAS가 응답할 경로 |

WEB과 WAS는 공인 IP를 받지 않는다. DB 서브넷에는 인터넷으로 나가는 기본 경로가 없다. NAT는 WEB·WAS가 패키지를 설치하고 WAS가 Secrets Manager에 접속하는 경로다. 기본값은 NAT 한 대 공유와 Single-AZ RDS다. 실습 WAS는 RDS 마스터 계정으로 `SELECT 1`을 실행하고 RDS CA로 TLS 인증서를 검증한다.

포트나 헬스 체크 경로처럼 EC2 초기 설정에 영향을 주는 값의 변경은 EC2 교체를 일으킬 수 있다. 반영 전에 `terraform plan`에서 교체 대상을 확인한다.

## Windows PowerShell에서 실행

`main.tf`가 있는 폴더에서 실행한다.

```powershell
$env:AWS_PROFILE = "terraform-lab"
aws sts get-caller-identity --profile terraform-lab
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
```

먼저 `aws_account_id`를 STS 응답의 `Account`로, `public_alb_ingress_cidrs`를 본인 인터넷 출구의 공인 IPv4 CIDR로 바꾼다. 계정에서 설정한 두 AZ를 사용할 수 있는지도 확인한다. 배포 역할에는 VPC, EC2, ALB, RDS 생성 권한과 WAS용 IAM 역할 및 인스턴스 프로파일 생성, `iam:PassRole` 권한이 필요하다.

```powershell
terraform init
terraform validate
terraform plan -out=three-tier.tfplan
```

기본 계획에서 외부·내부 ALB 각 하나, WEB·WAS 각각 두 대, RDS 하나가 생성되는지 확인한다. 적용하면 AWS 리소스가 생성되고 비용이 발생한다.

```powershell
terraform apply three-tier.tfplan
```

두 타깃 그룹에 Healthy 타깃이 등록되면 테스트한다. 아래 명령은 기본 HTTP 설정을 기준으로 한다.

```powershell
$webUrl = terraform output -raw web_url
$apiUrl = terraform output -raw api_url
curl.exe -i $webUrl
curl.exe -i $apiUrl
```

- `/`에서 `web=...`이 나오면 외부 ALB에서 Nginx까지 접속된 것이다.
- `/api`에서 HTTP 200과 `"db": "ok"`가 나오면 WAS가 RDS에서 `SELECT 1`을 실행한 것이다. `X-Web-Node` 헤더와 `was` 필드에서 처리한 서버를 확인할 수 있다.
- HTTPS 사용 시 ACM 인증서가 커버하는 도메인을 외부 ALB DNS에 연결하고, 그 도메인으로 접속한다.

실습 종료 후에는 같은 폴더와 프로필에서 삭제 계획을 확인한다. 기본 설정은 RDS 최종 스냅샷을 생성하지 않으므로 필요한 데이터는 삭제 전에 백업한다.

```powershell
terraform plan -destroy
terraform destroy
```
