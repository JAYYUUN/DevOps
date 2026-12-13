# WEB·WAS EC2의 로그와 시스템 지표를 CloudWatch로 보내기 위한 구성이다.
# Terraform은 CloudWatch에 로그 그룹을 만들고, WEB용과 WAS용 Agent 설정을 부팅 스크립트에 넣는다.
# EC2가 처음 부팅하면 스크립트가 설정을 three-tier.json에 저장하고 Agent를 시작한다.
# 이후 각 EC2의 Agent가 그 파일에 적힌 대로 로그와 지표를 CloudWatch에 전송한다.
#
# Nginx 접근 로그의 흐름
#   WEB EC2의 /var/log/nginx/access.log → 그 EC2의 CloudWatch Agent
#     → CloudWatch Logs의 /three-tier-lab/web 그룹 → i-.../nginx-access 스트림

# 1. 출발지 — EC2에서 읽을 로그 파일
locals {
  # WEB과 WAS에서 공통으로 수집하는 파일이다.
  # cloud-init은 부팅 스크립트 출력, messages는 시스템 메시지, audit는 OS 감사 기록이다.
  common_log_files = {
    cloud-init = "/var/log/cloud-init-output.log"
    messages   = "/var/log/messages"
    audit      = "/var/log/audit/audit.log"
  }

  # WEB은 공통 파일에 Nginx 로그 2개를, WAS는 Python 서비스 로그 1개를 추가한다.
  # 왼쪽 키는 로그 종류의 이름이며, 오른쪽 값은 Agent가 열 파일의 경로다.
  log_files_by_tier = {
    web = merge(local.common_log_files, {
      nginx-access = "/var/log/nginx/access.log"
      nginx-error  = "/var/log/nginx/error.log"
    })
    was = merge(local.common_log_files, {
      application = "/var/log/three-tier-was/app.log"
    })
  }
}

# 2. 목적지 — CloudWatch Logs에서 로그를 보관할 그룹
# 로그 그룹 아래에 로그 스트림이 생기고, 스트림에는 타임스탬프와 메시지를 담은 로그 이벤트가 쌓인다.
# project_name이 "three-tier-lab"일 때의 예시다. 인스턴스 ID와 로그 이벤트는 예시 값이다.
#
# CloudWatch Logs
# ├── /three-tier-lab/web                         (WEB 로그 그룹)
# │   ├── i-0123456789abcdef0/nginx-access         (WEB 1의 접근 로그 스트림)
# │   │   ├── 10:00:01 GET /health → HTTP 200      (로그 이벤트)
# │   │   └── 10:00:03 GET /api    → HTTP 200      (로그 이벤트)
# │   ├── i-0123456789abcdef0/nginx-error          (WEB 1의 오류 로그 스트림)
# │   └── i-0fedcba9876543210/nginx-access         (WEB 2의 접근 로그 스트림)
# └── /three-tier-lab/was                         (WAS 로그 그룹)
#     ├── i-00112233445566778/application          (WAS 1의 앱 로그 스트림)
#     └── i-00112233445566778/audit                (WAS 1의 감사 로그 스트림)
#
# 각 스트림의 전체 이름은 <인스턴스 ID>/<로그 종류>이며, 예시에는 스트림 일부를 표시했다.
resource "aws_cloudwatch_log_group" "tier" {
  # Terraform은 WEB 그룹과 WAS 그룹을 하나씩 만든다. 같은 계층의 EC2는 한 그룹을 공유한다.
  for_each = local.log_files_by_tier

  # 그룹 이름은 /<프로젝트명>/<계층> 형식이다. CloudWatch Logs는 수집한 로그를 14일간 보관한다.
  name              = "/${var.project_name}/${each.key}"
  retention_in_days = 14
}

locals {
  # 3. Agent 설정 — 위에서 정한 파일과 그룹을 연결하고 수집할 지표를 지정한다.
  # Terraform은 WEB용과 WAS용 설정을 하나씩 만든다. agent, metrics, logs는
  # EC2에 저장할 three-tier.json의 세 항목이다.
  cloudwatch_agent_settings = {
    for tier, log_files in local.log_files_by_tier : tier => {
      agent = {
        # metrics_collection_interval은 지표를 수집하는 간격(초)이다.
        # run_as_user를 root로 설정해 Agent가 audit.log처럼 접근이 제한된 파일을 읽을 수 있게 한다.
        metrics_collection_interval = 60
        run_as_user                 = "root"
      }

      metrics = {
        # namespace는 지표가 표시될 CloudWatch Metrics의 분류 이름이다.
        # append_dimensions로 인스턴스 ID를 붙여 EC2별로 지표를 볼 수 있다.
        # $$는 Terraform이 자리표시자를 넘기기 위한 표기다. Agent가 실행할 때 실제 ID를 채운다.
        namespace         = "CWAgent"
        append_dimensions = { InstanceId = "$${aws:InstanceId}" }

        metrics_collected = {
          # mem 측정값은 CloudWatch에 mem_used_percent로 표시된다.
          mem = { measurement = ["used_percent"] }
          disk = {
            # resources의 /는 루트 파일시스템이다. used_percent는 disk_used_percent로 표시된다.
            # drop_device는 장치 이름을 지표의 구분 기준에서 제외한다.
            resources   = ["/"]
            measurement = ["used_percent"]
            drop_device = true
          }
        }
      }

      logs = {
        logs_collected = {
          files = {
            # collect_list는 파일별로 Agent가 읽을 경로와 CloudWatch로 보낼 위치를 짝짓는다.
            collect_list = [
              for log_name, file_path in log_files : {
                # file_path는 EC2의 파일 경로, log_group_name은 CloudWatch의 로그 그룹이다.
                # log_stream_name은 그룹 안에서 로그를 구분한다. Terraform은 로그 종류를,
                # Agent는 실제 인스턴스 ID를 넣어 i-.../nginx-access 같은 이름을 만든다.
                file_path       = file_path
                log_group_name  = aws_cloudwatch_log_group.tier[tier].name
                log_stream_name = "{instance_id}/${log_name}"
              }
            ]
          }
        }
      }
    }
  }

  # 4. EC2에 전달 — 설정을 JSON으로 바꾸고 Agent 설치 스크립트에 넣는다.
  # main.tf는 이 스크립트를 각 계층의 EC2에 user_data로 전달한다.
  # 부팅 중에 스크립트가 JSON을 로컬에 쓰고, Agent에 그 파일을 읽으라고 지정한다.
  cloudwatch_setup = {
    for tier, settings in local.cloudwatch_agent_settings : tier => templatefile("${path.module}/templates/cloudwatch-agent.sh.tftpl", {
      agent_config = jsonencode(settings)
    })
  }
}
