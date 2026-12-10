# AWS 3-Tier Terraform 모듈 구조와 값의 흐름

## 1. 왜 모듈로 나누나?

이 프로젝트에는 외부 ALB와 내부 ALB가 하나씩 있다. 둘 다 ALB, 리스너, 타깃 그룹이 필요하고, 달라지는 것은 **어느 서브넷에 배치하고 어느 서버로 요청을 보낼지**다. 그래서 ALB를 만드는 코드는 `modules/alb/`에 한 번 작성하고, 루트 `main.tf`에서 서로 다른 값을 넣어 두 번 호출한다.

WEB과 WAS도 같은 원리다. EC2를 생성하고 디스크와 보안 그룹을 연결하는 코드는 `modules/compute/`에서 공유한다. WEB을 만들 때는 Nginx 설정을, WAS를 만들 때는 애플리케이션과 DB 접속 설정을 넘긴다.

이렇게 나누면 **환경별 사양은 `terraform.tfvars`에서**, **각 리소스를 만드는 방식은 해당 모듈에서**, **리소스 사이의 연결은 루트 `main.tf`에서** 관리할 수 있다.

## 2. `terraform.tfvars`, `variables.tf`, `main.tf`는 어떻게 이어지나?

이 세 파일의 역할은 **어떤 값을 받을지 선언하는 것**, **그 값에 실제 환경 설정을 넣는 것**, **설정값을 필요한 곳에 사용하는 것**으로 구분된다. 이때 먼저 구분해야 할 것은 **루트와 하위 모듈은 각각 자기 입력 변수를 가진다**는 점이다.

| 위치 | 이 프로젝트에서 하는 일 |
| --- | --- |
| 루트 `variables.tf` | 프로젝트 전체에서 받을 설정의 이름과 형태를 선언한다. 예를 들어 `network` 안에 `vpc_cidr`와 `subnets`가 들어간다고 정한다. |
| 루트 `terraform.tfvars` | 선언된 설정에 실제 값을 넣는다. 예를 들어 `network.vpc_cidr`에 `10.30.0.0/16`을 지정한다. |
| 루트 `main.tf` | 루트의 설정값을 읽고, 어느 모듈의 어느 입력으로 전달할지 연결한다. |
| 모듈의 `variables.tf` | 해당 모듈이 루트로부터 받을 입력을 선언한다. 예를 들어 `network` 모듈은 `vpc_cidr`라는 문자열 입력을 받는다. |
| 모듈의 `main.tf` | 전달받은 값을 AWS 리소스의 속성에 적용한다. 예를 들어 `vpc_cidr`를 VPC의 `cidr_block`에 사용한다. |

### 예시 1. `10.30.0.0/16`이 AWS VPC의 CIDR이 되기까지

**먼저 루트에서 입력의 형태와 실제 값을 정한다.** 아래 두 파일에서 `network`가 같은 이름으로 등장하는 이유는 하나가 변수를 선언하고, 다른 하나가 그 변수에 값을 지정하기 때문이다. 코드는 CIDR과 관련된 부분만 발췌했다.

```hcl
# 루트 variables.tf — 어떤 형태로 입력받을지 선언
variable "network" {
  type = object({
    vpc_cidr = string
    # 서브넷과 NAT 관련 항목 생략
  })
}
```

```hcl
# 루트 terraform.tfvars — 이번 배포에 사용할 실제 값
network = {
  vpc_cidr = "10.30.0.0/16"
  # 서브넷과 NAT 설정 생략
}
```

이렇게 설정하면 루트의 `.tf` 파일 어디에서든 **`var.network.vpc_cidr`**로 `10.30.0.0/16`을 읽을 수 있다. 여기까지는 루트가 사용할 값이 정해진 상태다. 이 값을 하위 모듈에 넘기는 연결은 **루트 `main.tf`의 `module` 블록**에 적는다.

```hcl
# 루트 main.tf
module "network" {
  source   = "./modules/network"
  vpc_cidr = var.network.vpc_cidr
  # 나머지 입력 생략
}
```

`vpc_cidr = var.network.vpc_cidr`는 **오른쪽에서 왼쪽으로** 읽으면 된다.

- **오른쪽 `var.network.vpc_cidr`** — 호출하는 쪽인 루트에서 읽은 값이다. 이 예시에서는 `10.30.0.0/16`이다.
- **왼쪽 `vpc_cidr`** — 호출되는 쪽인 `modules/network`가 받을 입력 이름이다. 이 이름은 `modules/network/variables.tf`에 선언되어 있다.

따라서 모듈 안에서는 같은 값을 **`var.vpc_cidr`**로 읽는다. 루트에서는 `network`라는 객체의 한 항목이었고, 모듈에 들어올 때는 `vpc_cidr`라는 입력 하나로 전달됐기 때문이다.

```hcl
# modules/network/variables.tf — 루트에서 받을 입력
variable "vpc_cidr" {
  type = string
}

# modules/network/main.tf — 받은 값을 VPC 속성에 적용
resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr
  # 나머지 속성 생략
}
```

`terraform apply`를 실행하면 AWS Provider가 이 리소스 정의에 따라 CIDR이 `10.30.0.0/16`인 VPC를 생성한다. AWS가 VPC ID를 부여하면 모듈 안에서 `aws_vpc.this.id`로 참조할 수 있다. `modules/network/outputs.tf`가 그 값을 `vpc_id`로 내보내고, 루트는 **`module.network.vpc_id`**로 받아 `security` 모듈에 전달한다. 그렇게 보안 그룹이 방금 만든 VPC 안에 배치된다.

여기서 **`var.network`는 루트 입력 변수**이고, **`module.network`는 루트가 호출한 모듈**이다. 이름은 둘 다 `network`지만, 앞의 `var`와 `module`을 보면 사용자 설정을 읽는지, 모듈의 출력을 읽는지 구분할 수 있다.

### 예시 2. 설정 이름과 모듈 입력 이름이 다를 때

WAS 포트를 보면 루트 `main.tf`의 역할이 더 분명해진다. `terraform.tfvars`에서는 `was.service_port`로 설정하지만, 내부 ALB 모듈에서는 이 값을 `target_port`라는 이름으로 받는다.

```hcl
# 루트 main.tf의 module "internal_alb" 블록에서 발췌
listener_port = var.internal_alb.listener_port
target_port   = var.was.service_port
```

예를 들어 두 값이 각각 `80`, `8081`이면, ALB 모듈의 `main.tf`는 `var.listener_port`를 사용해 **WEB의 요청을 80에서 받는 리스너**를 만들고, `var.target_port`를 사용해 **WAS의 8081로 요청을 보내는 타깃 그룹**을 만든다. 루트는 같은 `var.was.service_port`를 WAS 부팅 설정과 보안 그룹에도 전달한다.

그래서 **기존 WAS 포트를 변경할 때는 `terraform.tfvars` 한 곳만 수정**하면 된다. 이미 선언된 입력에 다른 값을 넣는 작업이기 때문이다. 반대로 **새로운 설정 항목을 추가할 때**는 루트 `variables.tf`에 입력을 선언하고, 루트 `main.tf`에서 사용할 모듈에 전달한다. 그 모듈이 새 입력을 받아야 한다면 모듈의 `variables.tf`에 선언하고, 모듈의 `main.tf`에서 실제 리소스 속성에 연결한다.


# AWS 3-Tier Terraform 모듈 구조와 값의 흐름

## 1. 왜 모듈로 나누나?

이 프로젝트에는 외부 ALB와 내부 ALB가 하나씩 있다. 둘 다 ALB, 리스너, 타깃 그룹이 필요하고, 달라지는 것은 **어느 서브넷에 배치하고 어느 서버로 요청을 보낼지**다. 그래서 ALB를 만드는 코드는 `modules/alb/`에 한 번 작성하고, 루트 `main.tf`에서 서로 다른 값을 넣어 두 번 호출한다.

WEB과 WAS도 같은 원리다. EC2를 생성하고 디스크와 보안 그룹을 연결하는 코드는 `modules/compute/`에서 공유한다. WEB을 만들 때는 Nginx 설정을, WAS를 만들 때는 애플리케이션과 DB 접속 설정을 넘긴다.

이렇게 나누면 **환경별 사양은 `terraform.tfvars`에서**, **각 리소스를 만드는 방식은 해당 모듈에서**, **리소스 사이의 연결은 루트 `main.tf`에서** 관리할 수 있다.

## 2. `terraform.tfvars`에 적은 값으로 VPC가 만들어지는 과정

서울 리전에 `10.30.0.0/16` 대역의 VPC를 만든다고 하자. 이때 루트 `variables.tf`에는 **프로젝트가 어떤 설정을 받을 수 있는지** 선언한다. 이 프로젝트에는 `network`라는 입력 변수가 있고, 그 안에 `vpc_cidr`, `subnets`, `nat_mode` 등의 항목이 있다. 실제로 사용할 CIDR과 서브넷 대역은 `terraform.tfvars`에서 정한다.

```hcl
# 루트 variables.tf — network 설정의 형태를 선언한다.
variable "network" {
  type = object({
    vpc_cidr = string
    # 서브넷과 NAT 관련 항목 생략
  })
}

# 루트 terraform.tfvars — 이번 배포에서 사용할 값을 지정한다.
network = {
  vpc_cidr = "10.30.0.0/16"
  # 서브넷과 NAT 설정 생략
}
```

두 파일을 함께 보면 `var.network.vpc_cidr`가 어디서 나오는지 알 수 있다. `var.network`는 루트 `variables.tf`에 선언한 `network` 변수이고, `.vpc_cidr`는 그 안에서 읽을 항목이다. 따라서 루트 `main.tf`에서 `var.network.vpc_cidr`를 읽으면 `terraform.tfvars`에 적은 `10.30.0.0/16`이 나온다.

이제 루트 `main.tf`는 그 값을 **VPC를 만드는 코드가 있는 모듈**에 넘긴다.

```hcl
# 루트 main.tf에서 발췌
module "network" {
  source   = "./modules/network"
  vpc_cidr = var.network.vpc_cidr
  subnets  = var.network.subnets
}
```

`source`는 사용할 모듈의 폴더다. `vpc_cidr = var.network.vpc_cidr`에서 **오른쪽은 루트에서 읽은 값**, **왼쪽은 모듈에 전달할 입력 이름**이다. 왼쪽 이름은 `modules/network/variables.tf`에 `variable "vpc_cidr"`로 선언되어 있다. 따라서 모듈 안에 들어오면 이 값은 `var.vpc_cidr`라는 이름으로 쓰인다. CIDR은 한 번만 정했고, 루트와 모듈에서 그 값을 부르는 이름이 달라진 것이다.

`modules/network/main.tf`는 받은 값을 VPC의 실제 속성에 연결한다.

```hcl
# modules/network/main.tf에서 발췌
resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr
}
```

이렇게 `terraform.tfvars`의 값이 `aws_vpc`의 `cidr_block`까지 연결되면, `terraform plan`에서 해당 CIDR로 VPC를 생성할 계획을 확인할 수 있다. `terraform apply`를 실행하면 AWS Provider가 루트 `providers.tf`에 설정된 계정과 리전에서 VPC를 생성한다. 같은 방식으로 `network` 모듈은 전달받은 AZ별 서브넷 설정과 NAT 설정을 사용해 서브넷, 게이트웨이, 라우팅 테이블을 구성한다.

## 3. 만들어진 리소스의 값이 다음 모듈로 이어지는 과정

VPC의 CIDR은 배포 전에 정할 수 있지만, **VPC ID는 AWS가 VPC를 생성하면서 부여한다.** 그런데 보안 그룹을 만들려면 바로 그 VPC ID가 필요하다. 이 둘을 연결하는 곳이 모듈의 `outputs.tf`와 루트 `main.tf`다.

```hcl
# modules/network/outputs.tf — 생성된 VPC의 ID를 루트에 제공한다.
output "vpc_id" {
  value = aws_vpc.this.id
}

# 루트 main.tf — 받아온 VPC ID를 security 모듈의 입력으로 넘긴다.
module "security" {
  source = "./modules/security"
  vpc_id = module.network.vpc_id
  # 허용할 IP와 포트 설정 생략
}
```

앞에서 본 **`var.network.vpc_cidr`는 사용자가 정한 설정값**이고, 여기서 보는 **`module.network.vpc_id`는 모듈이 만든 리소스에서 가져온 결과값**이다. `security` 모듈은 이 ID로 보안 그룹을 어느 VPC에 만들지 결정하고, 루트에서 함께 받은 포트 설정으로 계층 간 통신 규칙을 만든다. 그런 다음 생성한 보안 그룹 ID들을 `security_group_ids`로 반환한다.

이제 루트 `main.tf`에는 서버와 DB 배치에 필요한 값이 갖춰졌다. **`network`의 출력에서는 배치할 서브넷을 고르고, `security`의 출력에서는 연결할 보안 그룹을 고른다.** 이 값들이 DB에서 WAS, WEB을 거쳐 최종 접속 주소까지 다음과 같이 이어진다.

**RDS에서 WAS로.** 루트는 DB용 서브넷 ID, DB 보안 그룹 ID, `terraform.tfvars`의 MySQL 사양을 `rds` 모듈에 넘긴다. `rds` 모듈은 DB 서브넷 그룹과 MySQL 인스턴스를 만들고, **DB 접속 주소(`host`)와 인증 정보를 담은 Secret의 식별자(`secret_arn`)**를 반환한다. 루트는 이 둘을 `templates/was.sh.tftpl`에 채워 WAS 부팅 스크립트를 완성한다. 루트 `iam.tf`에 정의한 역할은 WAS가 그 Secret을 읽을 수 있게 한다.

**WAS에서 내부 ALB로.** 루트는 완성된 부팅 스크립트와 WAS용 서브넷·보안 그룹, EC2 사양을 `module "was"`에 넘긴다. 이 호출이 사용하는 코드는 `modules/compute/`에 있다. `compute` 모듈은 AZ별 서브넷과 `instances_per_az`를 조합해 EC2를 생성하므로, 기본 설정에서는 두 AZ에 WAS가 한 대씩 생긴다. 생성된 두 EC2의 ID는 `module.was.instance_ids`로 반환된다. 루트가 이 값을 내부 ALB 모듈의 `target_ids`에 넘기면, ALB 모듈은 두 WAS를 타깃 그룹에 등록한다.

**내부 ALB에서 WEB과 외부 ALB로.** 내부 ALB가 반환한 `module.internal_alb.dns_name`은 WEB 부팅 스크립트에 들어간다. 그래서 Nginx는 `/api` 요청을 어느 주소로 전달할지 알 수 있다. 루트는 이 스크립트로 `compute` 모듈을 다시 호출해 WEB 두 대를 만들고, 이번에는 `module.web.instance_ids`를 **외부 ALB**의 타깃으로 넘긴다. 마지막으로 루트 `outputs.tf`가 외부 ALB의 DNS와 리스너 포트를 조합해 `web_url`과 `api_url`을 출력한다.

배포 후 `api_url`에 접속하면 **실습 PC → 외부 ALB → WEB → 내부 ALB → WAS → RDS** 경로로 요청이 전달된다. 이 경로가 동작하는 이유는 앞 단계에서 얻은 **주소는 다음 서버의 접속 설정에**, **EC2 ID는 ALB의 타깃 설정에** 각각 연결했기 때문이다.

## 4. 어디를 수정해야 하나?

가령 **WAS 포트를 `8080`에서 `8081`로 바꾸고 싶다면** `terraform.tfvars`의 `was.service_port`를 수정한다. 루트 `main.tf`가 이미 이 값을 WAS 부팅 스크립트, 내부 ALB의 타깃 포트, 보안 그룹의 허용 포트에 함께 전달하고 있다. 따라서 세 곳의 코드를 개별적으로 수정할 필요가 없다.

반면 **Nginx가 `/api` 요청을 처리하는 방식**을 바꾸려면 `templates/web.sh.tftpl`을 수정한다. **어떤 보안 그룹끼리 통신할 수 있는지**를 바꾸려면 `modules/security/main.tf`를 수정한다. 두 경우 모두 기존 설정에 넣을 숫자나 문자열을 바꾸는 것이 아니라, 해당 구성 요소가 동작하는 방식을 바꾸는 작업이다.

**새로운 항목을 `terraform.tfvars`에서 조정할 수 있게 만들 때**는 앞의 연결을 그대로 따라가면 된다. 루트 `variables.tf`에 항목을 선언하고 `terraform.tfvars`에 값을 지정한다. 루트 `main.tf`에서 그 값을 필요한 모듈에 넘긴 뒤, 모듈의 `variables.tf`에서 입력을 선언하고 모듈의 `main.tf`에서 사용할 리소스 속성에 연결한다.
