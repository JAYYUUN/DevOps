# Terraform 상태 파일 이해하기

`terraform.tfstate`는 **Terraform 코드의 리소스 주소와 실제 AWS 리소스 ID를 연결하는 상태 파일**이다. 예를 들어 Terraform은 `module.public_alb.aws_lb.this`가 AWS의 어느 ALB를 가리키는지 상태에 기록한다. 이 연결을 이용해 다음 배포 때 같은 ALB를 조회하고 수정할 수 있다.

## 설정 파일과 상태 파일

| 파일 | 역할 |
| --- | --- |
| `main.tf`, `variables.tf` 등 | 만들고 싶은 인프라와 입력값의 형식을 정의한다. |
| `terraform.tfvars` | 이 환경에서 사용할 입력값을 지정한다. |
| `terraform.tfstate` | Terraform이 관리하는 리소스의 주소, 실제 ID, 속성, 출력값을 기록한다. |
| `terraform.tfstate.backup` | 로컬 상태가 갱신되기 전의 버전을 보관한다. 상태 작업 중에는 타임스탬프가 붙은 백업도 생길 수 있다. |

## 배포할 때 상태를 사용하는 방법

1. `terraform plan`은 상태에 기록된 ID로 AWS의 실제 리소스를 조회한다. 조회 결과를 현재 코드와 비교해 생성·변경·교체·삭제 계획을 보여준다.
2. `terraform apply`는 계획을 AWS에 적용하고, 결과를 상태에 기록한다. 다음 실행은 그 상태를 사용한다.
3. `terraform plan -destroy`는 현재 상태에서 관리하는 리소스를 기준으로 삭제 계획을 만든다. 계획을 적용하면 삭제된 리소스는 상태에서도 제거된다.

AWS 리소스가 살아 있는 상태에서 상태 파일을 잃어버리면 Terraform도 해당 리소스와의 연결을 잃는다. 이때 새로 적용하면 중복 리소스 생성이나 이름 충돌이 발생할 수 있다. 이전 상태를 복구하거나 기존 리소스를 `terraform import`로 연결한 뒤 계획을 검토한다. [Terraform 상태 공식 문서](https://developer.hashicorp.com/terraform/language/state)

## 상태를 조회하는 명령

프로젝트 디렉터리에서 다음 명령을 실행한다.

```powershell
terraform state list
terraform state show module.public_alb.aws_lb.this
```

`state list`는 관리 중인 리소스 주소를 보여준다. `state show`는 지정한 주소가 상태에 있을 때 그 리소스의 ID와 속성을 보여준다. 실습 리소스를 모두 삭제한 뒤에는 `state list`의 결과가 비어 있는지 확인한다.


## 상태 파일을 Git에 올리지 않는 이유

상태 파일과 저장한 실행 계획에는 계정·리소스 식별자, 인프라 구성, 설정에 따라 비밀번호나 토큰 같은 민감한 값이 포함될 수 있다. 저장소의 `.gitignore`는 로컬 상태와 백업, 실제 `.tfvars`, 실행 계획을 제외한다. 실습에서는 배포에 사용한 로컬 상태를 관리하고, 팀 작업에서는 접근 제어·암호화·잠금을 지원하는 원격 백엔드를 사용한다. [Terraform 민감 데이터 관리](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)
