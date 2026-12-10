# AWS 3-Tier Architecture · Terraform 모듈

AWS 서울 리전의 가용 영역(AZ) 두 곳에 WEB과 WAS를 한 대씩 배치한다. 외부 ALB가 WEB 두 대로 요청을 분산하고, WEB은 `/api` 요청을 내부 ALB를 통해 WAS로 전달한다. WAS는 RDS for MySQL에 접속한다.

| 구간 | 역할 |
| --- | --- |
| 서비스 트래픽 → 외부 ALB → WEB 2대 | 허용된 공인 IP에서 요청을 받고 Nginx로 전달 |
| WEB → 내부 ALB → WAS 2대 | Nginx가 `/api` 요청을 WAS로 전달 |
| WAS → RDS for MySQL | WAS가 MySQL에 연결해 `SELECT 1` 실행 |

WEB, WAS, RDS는 프라이빗 또는 격리 서브넷에 배치한다. WEB과 WAS는 NAT를 통해 패키지를 설치하고, WAS는 Secrets Manager에서 DB 인증 정보를 가져온다. 기본값은 **NAT Gateway 1대 공유, RDS Single-AZ**다.

## 1. 모듈화 구조

루트의 `main.tf`가 각 모듈을 호출하고, 한 모듈이 만든 값을 다른 모듈에 전달한다. 예를 들어 `network`가 만든 VPC와 서브넷을 `security`, `alb`, `compute`, `rds`에서 함께 사용한다.

| 경로 | 담당 |
| --- | --- |
| `modules/network/` | VPC, AZ별 서브넷, 인터넷 게이트웨이, NAT, 라우팅 테이블 |
| `modules/security/` | 각 계층의 보안 그룹 |
| `modules/alb/` | ALB, 리스너, 타깃 그룹, 헬스 체크. 외부용과 내부용으로 각각 호출 |
| `modules/compute/` | EC2, 디스크, 초기 설정 적용. WEB용과 WAS용으로 각각 호출 |
| `modules/rds/` | RDS for MySQL, DB 서브넷 그룹, Secrets Manager 관리형 비밀번호 |
| `templates/` | EC2 부팅 시 실행할 Nginx·WAS 설정과 데모 WAS 코드 |

## 2. 리소스 설정값 지정은 terraform.tfvars에서 커스터마이징

**`terraform.tfvars.example`을 `terraform.tfvars`로 복사한 뒤, `terraform.tfvars`를 수정한다.** 설정은 공통, 네트워크, 접근 제어, 외부 ALB, 내부 ALB, WEB, WAS, RDS로 나뉘어 있고 각 값 아래에 한 줄 설명이 있다.

| 리소스 설정값 | `terraform.tfvars`에서 수정할 설정값 |
| --- | --- |
| 배포 계정과 리전 | `aws_account_id`, `aws_region` |
| VPC, AZ별 서브넷, NAT 배치 | `network.vpc_cidr`, `network.subnets`, `network.nat_mode` |
| 외부 ALB에 접속할 공인 IP | `security.public_alb_ingress_cidrs` |
| ALB 리스너 포트와 헬스 체크 경로 | `public_alb`, `internal_alb`의 각 설정 |
| WEB·WAS 대수, 사양, 디스크, 서비스 포트 | `web`, `was`의 각 설정 |
| MySQL 버전, DB 사양, 포트, Multi-AZ, 백업 기간 | `rds`의 각 설정 |

`variables.tf`는 입력값의 타입, 기본값, 검증 규칙을 정의한다. `main.tf`는 실제 입력값을 필요한 모듈과 부팅 스크립트에 전달한다. VPC ID, EC2 ID, ALB DNS처럼 AWS가 생성하는 값은 모듈 출력으로 연결된다.

## 3. 리소스 설정값 하나를 변경하면 관련된 리소스의 설정값이 모두 변경되도록 함.

예를 들어 `terraform.tfvars`에서 **`was.service_port`를 `8080`에서 `8081`로 변경**하면, 루트 `main.tf`가 같은 값을 아래 세 곳에 전달한다.

1. WAS 부팅 스크립트에서 앱이 `8081`로 요청을 받는다.
2. 내부 ALB 타깃 그룹이 `8081`로 요청과 헬스 체크를 보낸다.
3. 보안 그룹이 내부 ALB에서 WAS로 가는 `8081` 트래픽을 허용한다.

WEB이 내부 ALB에 접속하는 포트는 별도 설정인 `internal_alb.listener_port`로 관리한다. **리스너 포트는 ALB가 요청을 받는 포트이고, 타깃 포트는 ALB가 서버에 요청을 보내는 포트**다.

| 리소스 설정값 | 함께 적용되는 곳 |
| --- | --- |
| `public_alb.listener_port` | 외부 ALB 리스너, 접속 허용 포트, Terraform 출력 URL |
| `internal_alb.listener_port` | 내부 ALB 리스너, Nginx 프록시 목적지, WEB에서 내부 ALB로 가는 보안 그룹 규칙 |
| `web.service_port` | Nginx 리스닝 포트, 외부 ALB 타깃 포트, WEB 보안 그룹 |
| `was.service_port` | WAS 리스닝 포트, 내부 ALB 타깃 포트, WAS 보안 그룹 |
| `rds.port` | MySQL 접속 포트, WAS의 DB 연결 설정, DB 보안 그룹 |
| 각 ALB의 `health_check_path` | ALB가 요청하는 경로와 WEB·WAS가 응답하는 경로 |

EC2 부팅 설정이 바뀌면 서버가 교체될 수 있다. 적용 전 `terraform plan`에서 교체 여부를 확인한다.

## 4. Windows PowerShell에서 배포

`main.tf`가 있는 폴더에서 실행한다.

```powershell
$env:AWS_PROFILE = "terraform-lab"
aws sts get-caller-identity --profile terraform-lab
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
```

먼저 `aws_account_id`에 STS 결과의 `Account`를 넣고, `security.public_alb_ingress_cidrs`에 접속할 PC나 사내망의 공인 IPv4 CIDR을 넣는다. 실습 PC 한 곳에서만 접속하려면 공인 IP 뒤에 `/32`를 붙인다.

```powershell
terraform init
terraform validate
terraform plan -out=three-tier.tfplan
```

계획에서 **ALB 2대, WEB 2대, WAS 2대, RDS 1개**와 네트워크·보안 리소스가 생성되는지 확인한 뒤 적용한다. 적용하면 AWS 비용이 발생할 수 있다.

```powershell
terraform apply three-tier.tfplan
```

기존 단일 파일 버전을 이미 배포했다면, 이 프로젝트는 별도 Terraform state를 사용하므로 그대로 적용할 때 새 리소스가 생성될 수 있다.

## 5. 연결 확인과 실습 정리

두 ALB 타깃 그룹에서 타깃이 `Healthy`가 되면 기본 HTTP 구성에서 아래 명령을 실행한다.

```powershell
curl.exe -i (terraform output -raw web_url)
curl.exe -i (terraform output -raw api_url)
```

- `/`에서 `web=...`이 나오면 **외부 ALB → Nginx** 구간이 연결된 것이다.
- `/api`에서 HTTP 200과 `"db": "ok"`가 나오면 **Nginx → 내부 ALB → WAS → MySQL**까지 연결된 것이다. `X-Web-Node` 헤더와 `was` 필드에서 요청을 처리한 서버를 확인할 수 있다.

실습이 끝나면 같은 AWS 프로필과 작업 폴더에서 삭제 계획을 확인한 뒤 정리한다. 기본 설정은 RDS 삭제 시 최종 스냅샷을 생성하지 않으므로 필요한 데이터는 먼저 백업한다.

```powershell
terraform plan -destroy
terraform destroy
```
