# Windows에서 AWS Terraform 시작하기

Windows PowerShell에서 Terraform을 설치하고, AWS 서울 리전(`ap-northeast-2`)을 대상으로 인증을 설정한다. 마지막에는 Terraform이 실제로 어떤 AWS 계정에 연결되는지 조회한다. 이 예제에는 AWS 리소스를 생성하는 설정이 없으므로 `terraform plan`까지만 실행하면 된다.

## 1. Terraform CLI와 AWS CLI 설치

**Terraform CLI**는 `.tf` 파일을 읽어 인프라 변경 계획을 만들고 적용한다. **AWS CLI v2**는 이 실습에서 AWS 인증 정보를 등록하고, 어느 계정으로 접속했는지 확인하는 데 사용한다. Terraform은 AWS Provider를 통해 AWS API를 직접 호출하며, 로컬 AWS 프로필을 함께 사용할 수 있다.

PowerShell에서 설치한다. 이미 설치한 도구는 건너뛴다.

```powershell
winget install --id Hashicorp.Terraform --exact
msiexec.exe /i https://awscli.amazonaws.com/AWSCLIV2.msi
```

설치가 끝나면 PowerShell을 새로 열고 두 명령이 버전을 출력하는지 확인한다.

```powershell
terraform version
aws --version
```

`winget`을 사용할 수 없는 환경에서는 Windows용 Terraform ZIP을 내려받아 압축을 풀고, `terraform.exe`가 들어 있는 폴더를 Windows 사용자 `Path`에 추가한다. [Terraform 다운로드](https://developer.hashicorp.com/terraform/install) · [AWS CLI 설치](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)

## 2. AWS 프로필 설정

AWS 프로필은 **어느 AWS 자격 증명과 기본 설정을 사용할지 이름으로 지정하는 방식**이다. 이 실습에서는 `terraform-lab`이라는 프로필을 만들고 AWS CLI와 Terraform에서 함께 사용한다. 계정에서 사용하는 인증 방식에 따라 아래 두 방법 중 하나를 실행한다.

### IAM 사용자 Access Key로 연결하는 경우

IAM 사용자에게 발급한 **Access Key ID**와 **Secret Access Key**를 준비한다. 콘솔의 액세스 키 생성 화면에서 사용 사례를 묻는다면 **Command Line Interface(CLI)**를 선택한다. AWS에서 실행할 수 있는 작업은 해당 IAM 사용자에게 부여된 권한으로 결정된다. [IAM 사용자 자격 증명으로 AWS CLI 인증](https://docs.aws.amazon.com/cli/latest/userguide/cli-authentication-user.html)

```powershell
aws configure --profile terraform-lab
```

| 입력 항목 | 입력값 |
| --- | --- |
| AWS Access Key ID | 발급받은 Access Key ID |
| AWS Secret Access Key | 같은 키 쌍의 Secret Access Key |
| Default region name | `ap-northeast-2` |
| Default output format | `json` |

키는 AWS 프로필에 입력하고 `.tf` 파일이나 Git에 넣지 않는다. `Configure AWS skills and the AWS MCP server for your AI coding agent(s)?`가 나오면 `n`을 입력한다. 이 메뉴는 AI 코딩 도구용 연동 설정이므로 Terraform 실습에서는 건너뛰어도 된다. [AWS CLI 프로필 설정](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html) · [AWS Agent Toolkit 설정](https://docs.aws.amazon.com/cli/latest/reference/configure/agent-toolkit.html)

### IAM Identity Center(SSO)로 연결하는 경우

회사나 조직에서 SSO를 사용하는 경우 관리자에게 받은 **SSO 시작 URL, SSO 리전, 대상 계정과 역할**을 사용한다. `SSO region`은 조직의 IAM Identity Center가 설정된 리전이다. AWS 리소스를 조회할 기본 리전에는 `ap-northeast-2`를 입력한다.

```powershell
aws configure sso --profile terraform-lab
aws sso login --profile terraform-lab
```

첫 번째 명령은 SSO 프로필을 만든다. 두 번째 명령은 브라우저에서 로그인해 임시 자격 증명을 사용할 수 있게 한다. 세션이 만료되면 로그인 명령을 다시 실행한다. [AWS CLI SSO 설정](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)

## 3. 접속 계정과 EC2 조회 권한 확인

먼저 프로필을 명시해서 **AWS가 현재 요청을 어느 계정과 사용자 또는 역할의 요청으로 인식하는지** 확인한다.

```powershell
aws sts get-caller-identity --profile terraform-lab
```

응답의 `Account`는 AWS 계정 ID이고, `Arn`은 현재 인증에 사용된 IAM 사용자 또는 역할을 식별한다. 두 값이 실습용 계정과 기대한 사용자 또는 역할에 해당하는지 확인한다.

같은 PowerShell에서 환경 변수로 프로필을 선택한다. 이후 이 창에서 실행하는 Terraform은 AWS Provider의 기본 인증 설정을 통해 이 프로필을 사용할 수 있다. PowerShell을 새로 열면 이 줄을 다시 실행한다.

```powershell
$env:AWS_PROFILE = "terraform-lab"
```

EC2도 다룰 예정이라면 별도로 조회 권한을 확인한다.

```powershell
aws ec2 describe-instances --region ap-northeast-2 --max-results 5 --profile terraform-lab
```

STS 조회가 성공해도 EC2 권한은 IAM 정책에 따라 달라진다. EC2 조회에서 `403`이나 `UnauthorizedOperation`이 발생하면 해당 사용자 또는 역할에 `ec2:DescribeInstances` 권한이 있는지 확인한다. EC2 생성에는 별도의 권한이 필요하다. 아래 Terraform 연결 테스트는 STS 계정 정보만 조회하므로 EC2 조회 권한 없이도 진행할 수 있다. [STS GetCallerIdentity](https://docs.aws.amazon.com/STS/latest/APIReference/API_GetCallerIdentity.html) · [EC2 DescribeInstances](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_DescribeInstances.html) · [AWS Provider 인증 설정](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)

## 4. Terraform에서 AWS 연결 테스트

PowerShell에서 실습 폴더를 만들고 메모장으로 `main.tf`를 연다.

```powershell
mkdir terraform-aws-lab
cd terraform-aws-lab
notepad main.tf
```

아래 내용을 붙여넣고 파일명이 `main.tf`인지 확인한 뒤 저장한다.

```hcl
terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

provider "aws" {
  region = "ap-northeast-2"
}

data "aws_caller_identity" "current" {}

output "aws_account_id" {
  value = data.aws_caller_identity.current.account_id
}
```

| 설정 | 하는 일 |
| --- | --- |
| `required_providers` | AWS API 연동에 사용할 `hashicorp/aws` Provider를 지정한다. Provider란 Terraform 코드를 CSP(AWS, NCP 등)가 이해할 수 있는 API 형태로 변환해주는 중개 역할을 한다.|
| `provider "aws"` | AWS Provider가 사용할 기본 리전을 서울로 지정한다. |
| `data "aws_caller_identity"` | AWS API를 호출해 현재 인증된 계정의 정보를 읽는다. |
| `output "aws_account_id"` | 조회한 AWS 계정 ID를 계획 결과에 표시한다. |

`main.tf`를 저장한 폴더에서 순서대로 실행한다.

```powershell
terraform init
terraform validate
terraform plan
```

| 명령 | 하는 일 |
| --- | --- |
| `terraform init` | 현재 폴더를 초기화하고 AWS Provider를 내려받는다. |
| `terraform validate` | 파일의 문법과 설정 구조를 검사한다. AWS 인증 확인은 다음 단계에서 한다. |
| `terraform plan` | 이 예제에서는 AWS에 접속해 계정 ID를 조회하고, 계획 결과에 표시한다. |

`terraform plan`의 **`Changes to Outputs` 아래 `aws_account_id`**가 3단계의 `Account`와 같으면 AWS CLI와 Terraform이 같은 계정에 연결된 것이다. 연결 확인은 여기서 완료된다. [Terraform AWS 시작 가이드](https://developer.hashicorp.com/terraform/tutorials/aws-get-started/aws-create) · [AWS 계정 정보 조회 데이터 소스](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity)

## 오류 해결

### Partial credentials found in shared-credentials-file

`missing: aws_secret_access_key`가 나오면 AWS CLI가 읽은 프로필에 Secret Access Key가 빠졌다는 뜻이다. 먼저 `--profile terraform-lab`을 붙여 의도한 프로필을 사용하는지 확인한다. 해당 프로필에서도 같은 오류가 나면 같은 키 쌍의 두 값을 다시 등록한다.

```powershell
aws configure --profile terraform-lab
aws sts get-caller-identity --profile terraform-lab
```

발급 당시 Secret Access Key를 저장하지 않았다면 기존 비밀 값을 다시 볼 수 없으므로 새 키를 발급받아 등록한다. [IAM 액세스 키 관리](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html)
