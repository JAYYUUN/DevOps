# AWS 3-Tier Architecture · Terraform 모듈

# AWS 3-Tier Terraform 모듈 구조와 값의 흐름

## 1. 왜 모듈로 나누는가?

이 프로젝트에는 외부 ALB와 내부 ALB가 하나씩 있다. 둘 다 ALB, 리스너, 타깃 그룹이 필요하고, 달라지는 것은 **어느 서브넷에 배치하고 어느 서버로 요청을 보낼지**다. 그래서 ALB를 만드는 코드는 `modules/alb/`에 한 번 작성하고, 루트 `main.tf`에서 서로 다른 값을 넣어 두 번 호출한다.

WEB과 WAS도 같은 원리다. EC2를 생성하고 디스크와 보안 그룹을 연결하는 코드는 `modules/compute/`에서 공유한다. WEB을 만들 때는 Nginx 설정을, WAS를 만들 때는 애플리케이션과 DB 접속 설정을 넘긴다.

이렇게 나누면 **환경별 사양은 `terraform.tfvars`에서**, **각 리소스를 만드는 방식은 해당 모듈에서**, **리소스 사이의 연결은 루트 `main.tf`에서** 관리할 수 있다.

## 2. 디렉토리와 파일은 어떻게 구성되는가?

`terraform plan`을 실행하는 프로젝트 폴더가 **루트**다. 그 아래 `modules/`에 `network`, `security`, `alb`, `compute`, `rds` 다섯 개의 모듈이 있다. 루트와 모듈에는 이름이 같은 파일이 있지만 담당하는 범위가 다르다.

| 파일 | 루트에서 하는 일 | 모듈 안에서 하는 일 |
| --- | --- | --- |
| `variables.tf` | `network`, `web`, `was`, `rds`처럼 프로젝트 전체에서 사용할 설정의 타입과 기본값을 정의한다. | 해당 모듈이 호출될 때 받을 입력을 정의한다. 예를 들어 `network` 모듈은 `vpc_cidr`와 `subnets`를 받는다. |
| `main.tf` | 모듈을 호출하고, 설정값과 다른 모듈의 결과를 필요한 곳에 전달한다. | 전달받은 값으로 실제 AWS 리소스를 정의한다. 예를 들어 `network` 모듈은 VPC, 서브넷, 라우팅 테이블을 구성한다. |
| `outputs.tf` | 접속 URL과 EC2 ID처럼 배포 후 사용자가 `terraform output`으로 확인할 값을 정의한다. | VPC ID나 ALB DNS처럼 루트에서 꺼내 쓸 값을 정의한다. |
| `versions.tf` | 사용할 Terraform과 AWS Provider의 버전 범위를 지정한다. | 해당 모듈에서 사용하는 Provider가 `hashicorp/aws`임을 선언한다. |

루트에는 다음 파일도 있다.

- **`terraform.tfvars.example` / `terraform.tfvars`** — 예시 파일을 `terraform.tfvars`로 복사하고, 계정 ID, CIDR, 포트, 서버 사양 등 실제 배포값을 적는다.
- **`providers.tf`** — 배포할 AWS 계정과 리전을 설정하고 기본 EC2 AMI를 조회한다. `.terraform.lock.hcl`에는 선택된 Provider 버전이 기록된다.
- **`iam.tf`** — WAS가 해당 RDS의 인증 정보를 Secrets Manager에서 읽을 수 있도록 IAM 역할과 인스턴스 프로파일을 구성한다.
- **`templates/`** — WEB과 WAS의 부팅 스크립트가 있다. 루트 `main.tf`가 스크립트에 포트, 내부 ALB 주소, DB 주소를 채워 `compute` 모듈로 넘긴다.

## 3. 루트 `main.tf`는 어떤 값을 주고받나?

루트 `main.tf`가 모듈에 넘기는 값에는 두 종류가 있다. **CIDR이나 포트는 사용자가 정하므로 `terraform.tfvars`에서 읽고**, **VPC ID나 ALB 주소는 AWS가 생성하므로 해당 모듈의 출력에서 가져온다.** 모듈의 출력은 `module.<호출 이름>.<출력 이름>`으로 읽는다.

| 루트의 모듈 호출 | 루트가 모듈에 넘기는 주요 입력 | 모듈에서 받아오는 출력과 사용처 |
| --- | --- | --- |
| `module.network` | VPC CIDR, AZ별 서브넷 CIDR, NAT 배치 방식 | `vpc_id`는 보안 그룹과 ALB 구성에 사용한다. `subnet_ids`는 WEB·WAS·ALB·RDS를 배치할 때 사용한다. |
| `module.security` | VPC ID, 외부 접속 허용 CIDR, 각 계층의 리스너·서비스 포트 | `security_group_ids`에서 계층별 보안 그룹 ID를 꺼내 ALB, EC2, RDS에 연결한다. |
| `module.rds` | DB 서브넷 ID, DB 보안 그룹 ID, MySQL 사양·포트·백업 설정 | `host`는 WAS의 DB 접속 주소가 된다. `secret_arn`은 WAS가 읽을 DB 인증 정보를 가리킨다. |
| `module.was` | WAS 서브넷·보안 그룹 ID, EC2 사양, IAM 프로파일, DB 접속 정보를 넣은 부팅 스크립트 | `instance_ids`를 내부 ALB에 넘겨 WAS를 타깃으로 등록한다. |
| `module.internal_alb` | WAS 서브넷, 내부 ALB 보안 그룹, 리스너 포트, WAS 포트와 EC2 ID | `dns_name`을 WEB의 Nginx 설정에 넣는다. Nginx가 `/api` 요청을 전달할 주소다. |
| `module.web` | WEB 서브넷·보안 그룹 ID, EC2 사양, 내부 ALB 주소를 넣은 부팅 스크립트 | `instance_ids`를 외부 ALB에 넘겨 WEB을 타깃으로 등록한다. |
| `module.public_alb` | 퍼블릭 서브넷, 외부 ALB 보안 그룹, 리스너 설정, WEB 포트와 EC2 ID | `dns_name`으로 루트 `outputs.tf`에서 최종 접속 주소인 `web_url`과 `api_url`을 만든다. |

### 예시 1. VPC CIDR을 넘기고 VPC ID를 받아오는 과정

`terraform.tfvars`에서 VPC CIDR을 `10.30.0.0/16`으로 정했다고 하자. 루트 `main.tf`에서 이 값이 쓰이는 부분은 다음과 같다.

```hcl
# 루트 main.tf에서 관련 입력만 발췌
module "network" {
  source   = "./modules/network"
  vpc_cidr = var.network.vpc_cidr
}

module "security" {
  source = "./modules/security"
  vpc_id = module.network.vpc_id
}
```

`source`는 사용할 모듈의 폴더다. `vpc_cidr = var.network.vpc_cidr`는 **오른쪽에서 루트의 설정값을 읽어 왼쪽의 모듈 입력에 넣는다**는 뜻이다. 따라서 `modules/network/main.tf`에서 `var.vpc_cidr`를 읽으면 `10.30.0.0/16`이 들어 있다.

이 CIDR로 VPC가 생성되면 AWS가 VPC ID를 부여한다. `modules/network/outputs.tf`는 그 ID를 `vpc_id`로 내보낸다. 두 번째 블록에서 루트가 `module.network.vpc_id`를 읽어 `security` 모듈에 전달하므로, **보안 그룹이 방금 만든 VPC 안에 생성된다.**

### 예시 2. WAS 포트를 한 곳에서 바꿔 여러 리소스에 적용하는 과정

`terraform.tfvars`에서 `was.service_port`를 `8081`로 설정하면, 루트 `main.tf`는 그 값 하나를 세 곳에 전달한다.

| 값을 받는 곳 | `8081`이 의미하는 것 |
| --- | --- |
| WAS 부팅 스크립트 | 애플리케이션이 `8081` 포트에서 요청을 받는다. |
| 내부 ALB 모듈의 `target_port` | ALB가 WAS의 `8081` 포트로 요청을 보낸다. |
| 보안 모듈의 WAS 포트 | 내부 ALB에서 WAS의 `8081`로 가는 트래픽을 허용한다. |

여기서 **내부 ALB가 WEB의 요청을 받는 포트**는 `internal_alb.listener_port`로 따로 정한다. 이 값이 `80`이면 실제 요청 경로는 **WEB → 내부 ALB의 `80` → WAS의 `8081`**이 된다. 각 포트를 한 곳에서 정하고, 그 포트를 사용하는 모든 구성 요소에 루트 `main.tf`가 같은 값을 전달하는 구조다.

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
