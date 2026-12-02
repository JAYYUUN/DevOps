# NHN Cloud 공공 RDS for MySQL 최신 백업 내보내기

## 개요

NHN Cloud 공공 KR1(판교)의 RDS for MySQL에서 생성한 자동 백업 중 완료된 최신 FULL 백업 1개를 Object Storage로 내보내는 스크립트다. 대상 DB 인스턴스의 자동 백업은 미리 설정해 두어야 한다. 이 스크립트는 RDS for MySQL API v4.0과 KR1 Object Storage를 사용한다.

## 인증 및 백업 처리 흐름

RDS API를 호출할 때 RDS for MySQL Appkey 또는 프로젝트 통합 Appkey와 임시 인증 토큰을 사용한다. 스크립트는 실행할 때마다 JSON에 입력한 User Access Key ID와 Secret Access Key로 토큰을 자동 발급받는다. 토큰으로 백업 목록과 상세 정보 조회, 내보내기 요청, 작업 상태 조회를 수행한다. cron으로 실행할 때도 토큰을 자동 발급하므로 토큰 자체를 설정 파일에 입력할 필요는 없다.

User Access Key를 발급한 NHN Cloud 계정 또는 IAM 계정에는 대상 프로젝트에서 다음 권한이 필요하다.

- `RDSforMySQL:Backup.List`
- `RDSforMySQL:Backup.Get`
- `RDSforMySQL:Backup.Export`
- `RDSforMySQL:Job.Get`

인증이 끝나면 대상 DB 인스턴스의 자동 백업을 조회한다. 완료된 백업을 생성 시각 기준 최신순으로 확인하고, 백업 상세 정보의 `backupMethodType`이 `FULL`인 첫 번째 백업을 선택한다. 이미 내보낸 백업이면 종료하고, 아직 처리하지 않은 백업이면 RDS 내보내기 API를 호출한다.

내보내기 요청에는 백업 ID와 Object Storage 인증정보, 컨테이너 이름, 저장 경로를 전달한다. RDS가 Object Storage로 백업 파일을 직접 전송한다.

스크립트는 내보내기 작업이 완료되면 JSON의 Object Storage 테넌트 ID, 계정 ID, API 비밀번호로 IaaS 토큰을 별도로 발급받아 객체를 조회한다. 대상 경로로 시작하는 0바이트 초과 객체가 확인되면 해당 백업을 처리한 것으로 기록한다. 백업의 무결성과 복원 가능 여부는 별도로 검증해야 한다.

처리 기록은 설정 파일과 같은 디렉터리의 `nhn-mysql-export.state.json`에 저장해 다음 실행에서 중복 처리를 막는다. 이전에 시작한 작업이 있으면 먼저 이어서 확인한다. 과거의 미처리 백업은 건너뛰며, Object Storage에 저장된 기존 백업은 삭제하지 않는다.

## JSON 설정값

`nhn-mysql-export.example.json`을 `nhn-mysql-export.json`으로 복사한 뒤 다음 값을 입력한다.

| 항목 | 입력값 |
| --- | --- |
| `user_access_key_id` | NHN Cloud 공공 API 보안 설정에서 발급한 **User Access Key ID** |
| `secret_access_key` | 위 User Access Key ID와 함께 발급된 **Secret Access Key** |
| `rds_appkey` | 대상 프로젝트의 **RDS for MySQL 서비스 Appkey** 또는 **프로젝트 통합 Appkey** |
| `db_instance_id` | 백업 대상 **MySQL DB 인스턴스 UUID** |
| `storage_tenant_id` | 대상 Object Storage의 API 엔드포인트 설정에서 확인한 **테넌트 ID** |
| `storage_username` | Object Storage에 접근할 **NHN Cloud 계정 ID 또는 IAM 계정 ID** |
| `storage_api_password` | Object Storage API 엔드포인트 설정에서 설정한 **API 비밀번호** |
| `storage_container` | 백업을 저장할 **기존 KR1 Object Storage 컨테이너 이름** |
| `storage_prefix` | 컨테이너 안의 백업 경로 접두사. 기본값 `mysql-rds`를 사용하면 `mysql-rds/{backupId}` 경로로 내보낸다. |

실제 인증정보를 입력한 JSON 파일은 GitHub에 올리지 않는다. 설정 파일 권한은 `chmod 600 nhn-mysql-export.json`으로 지정한다.

## 실행 및 cron 설정

아래는 파일을 `/home/ubuntu/nhn-mysql-backup-export`에 둔 경우다. 실제 설치 경로에 맞춰 명령의 경로를 변경한다.

먼저 설정 파일을 준비한다.

```bash
cd /home/ubuntu/nhn-mysql-backup-export
cp -i nhn-mysql-export.example.json nhn-mysql-export.json
chmod 600 nhn-mysql-export.json
vi nhn-mysql-export.json
```

설정값을 입력한 뒤 수동으로 실행한다.

```bash
python3 nhn_mysql_export.py --config nhn-mysql-export.json
```

정상 실행을 확인한 뒤 서버 시간과 Python 경로를 확인하고 로그 디렉터리를 만든다.

```bash
date
command -v python3
mkdir -p /home/ubuntu/nhn-mysql-backup-export/logs
crontab -e
```

### cron 실행 로그 저장 경로

실행 결과와 오류 메시지는 다음 파일에 함께 저장된다.

```text
/home/ubuntu/nhn-mysql-backup-export/logs/nhn-mysql-export.log
```

`>>`는 실행 결과를 로그 파일에 추가하고, `2>&1`은 오류 메시지도 같은 파일로 보낸다. 로그 파일은 첫 실행 시 생성된다. 상위 `logs` 디렉터리가 없으면 로그 파일을 열 수 없어 스크립트 실행이 시작되지 않는다.

아래 예시는 매일 06:00에 실행한다. 실행 시각은 서버의 cron 시간대 기준이며, RDS 자동 백업이 완료된 이후로 잡는다. Python 경로는 `command -v python3`의 결과에 맞춘다.

```cron
0 6 * * * /usr/bin/python3 /home/ubuntu/nhn-mysql-backup-export/nhn_mysql_export.py --config /home/ubuntu/nhn-mysql-backup-export/nhn-mysql-export.json >> /home/ubuntu/nhn-mysql-backup-export/logs/nhn-mysql-export.log 2>&1
```

등록 내용과 실행 로그는 다음 명령으로 확인한다.

```bash
crontab -l
tail -n 50 /home/ubuntu/nhn-mysql-backup-export/logs/nhn-mysql-export.log
```

## 참고 문서

- [NHN Cloud 공공 RDS for MySQL API v4.0](https://docs.gov-nhncloud.com/ko/Database/RDS%20for%20MySQL/ko/api-guide-v4.0-gov/)
