# NHN Cloud 공공 RDS for MySQL 로그 백업

## 개요

RDS for MySQL의 Error, General, Audit, Binary Log를 API로 조회하고 Object Storage로 내보내는 Bash 스크립트다. Rocky Linux를 기준으로 하며, 환경별 설정값은 `.env`로 분리한다.

## 인증 및 백업 처리 흐름

RDS 로그 목록 조회와 내보내기 API를 호출할 때는 RDS for MySQL Appkey와 인증 토큰이 필요하다. 스크립트는 실행할 때마다 `.env`에 입력한 User Access Key ID와 Secret Access Key로 토큰을 자동 발급받아 사용한다. 토큰을 직접 발급하거나 저장해 둘 필요는 없다.

인증 후 대상 DB 인스턴스의 로그 목록을 조회하고 Error, General, Audit Log와 `mysql-bin.숫자` 형식의 Binary Log를 선택한다. 선택한 파일 목록과 Object Storage 인증정보, 컨테이너, 저장 경로를 RDS 로그 내보내기 API에 전달한다.

실제 로그 파일은 RDS 서비스에서 Object Storage로 내보낸다. 실행 서버는 인증과 API 호출만 수행한다. 저장 경로에는 실행 시점의 한국 날짜(`YYYY/MM/DD`)를 붙인다.

예를 들어 `OBJ_CONTAINER="log"`, `OBJ_BACKUP_PREFIX="db_log_backup"`이면 다음 경로로 내보내기를 요청한다.

```text
log/
└── db_log_backup/
    └── 2026/
        └── 12/
            └── 04/
```

이 코드는 최신 로그 1개만 선택하는 방식이 아니라, 조회 응답에 포함된 대상 로그를 모두 선택한다.

성공 메시지와 Job ID는 **내보내기 요청이 접수됐다는 의미**이며, 작업 완료와 실제 객체 저장 여부는 별도로 확인해야 한다.

## 백업 대상 로그

| 로그 유형 | 설명 |
|---|---|
| ERROR | DB 오류, 시작 및 종료 관련 로그 |
| GENERAL | DB 접속 및 SQL 요청 로그 |
| AUDIT | DB 사용자 접속 및 감사 이벤트 로그 |
| BINLOG | 데이터 변경 이력 및 복제·복구에 사용되는 바이너리 로그 |

Slow Query Log와 Backup Log는 백업 대상에서 제외한다.

## 파일 구성

| 파일 | 용도 |
|---|---|
| `rds_mysql_log_backup.sh` | 인증 토큰 발급, 로그 목록 조회 및 내보내기 요청 |
| `.env.example` | 환경 설정 예시. `.env`로 복사한 뒤 실제 값 입력 |
| `.gitignore` | 실제 `.env`와 실행 로그의 Git 추적 제외 |
| `README.md` | 스크립트 구성 및 실행 방법 안내 |

## 사전 준비

- 대상 Object Storage 컨테이너를 미리 생성한다.
- 수집하려는 로그가 RDS for MySQL에서 생성되고 있어야 한다.
- User Access Key를 발급한 계정에 RDS 로그 조회 및 내보내기 권한이 있어야 한다.
- Object Storage 인증정보에 대상 컨테이너의 객체 저장 권한이 있어야 한다.
- 실행 서버에서 NHN Cloud 공공 인증 API 및 RDS 관리 API로 HTTPS 통신이 가능해야 한다.

## 환경 설정값

`.env.example` 파일을 `.env`로 복사한 뒤 실제 환경에 맞게 설정값을 입력한다.

```bash
cp .env.example .env
chmod 600 .env
vi .env
```

| 항목 | 실제 넣을 값 |
|---|---|
| `RDS_API_URL` | 공공 KR1 기준 `https://kr1-rds-mysql.api.gov-nhncloudservice.com`. DB 접속 주소가 아닌 RDS 관리 API 주소 |
| `RDS_DB_INSTANCE_ID` | 로그를 내보낼 MySQL DB 인스턴스 UUID. DB 이름이나 접속 IP가 아님 |
| `RDS_APP_KEY` | 대상 프로젝트 RDS for MySQL의 Appkey |
| `RDS_USER_ACCESS_KEY_ID` | NHN Cloud 공공 계정의 API 보안 설정에서 발급한 User Access Key ID |
| `RDS_SECRET_ACCESS_KEY` | 위 User Access Key ID와 함께 발급된 Secret Access Key |
| `OBJ_TENANT_ID` | 대상 Object Storage의 API 엔드포인트 설정에서 확인한 테넌트 ID |
| `OBJ_USERNAME` | Object Storage에 접근할 NHN Cloud 계정 ID 또는 IAM 계정 ID. User Access Key ID가 아님 |
| `OBJ_PASSWORD` | Object Storage API 비밀번호. 계정 로그인 비밀번호나 Secret Access Key가 아님 |
| `OBJ_CONTAINER` | 백업을 저장할 기존 Object Storage 컨테이너 이름. 예: `log` |
| `OBJ_BACKUP_PREFIX` | 컨테이너 내부의 로그 저장 경로. 예: `db_log_backup`. 앞뒤에 `/`와 날짜를 넣지 않음 |

실제 인증정보를 입력한 `.env`는 GitHub에 올리지 않는다.

토큰 발급 주소는 코드에 공공 환경 주소로 지정되어 있으므로 다른 환경에서 재사용할 때는 해당 주소도 확인한다.

## 실행

아래는 폴더를 `/home/rocky/rds-mysql-log-backup`에 둔 경우다. 경로가 다르면 실행 명령과 cron의 경로도 같이 변경한다.

### 1. 필수 패키지 설치

Rocky Linux에서 필요한 도구를 설치한다.

```bash
sudo dnf install -y curl python3
```

설치된 버전을 확인한다.

```bash
curl --version
python3 --version
```

`curl`은 `--fail-with-body` 옵션을 지원하는 7.76.0 이상 버전이 필요하다.

### 2. 파일 권한 설정

```bash
cd /home/rocky/rds-mysql-log-backup
chmod 600 .env
chmod 700 rds_mysql_log_backup.sh
```

### 3. 스크립트 실행

```bash
./rds_mysql_log_backup.sh
```

### 4. 실행 결과 확인

정상적으로 요청이 접수되면 다음과 같은 메시지가 출력된다.

```text
[INFO] 백업 대상: ...
[INFO] 로그 내보내기 요청 성공
[INFO] Job ID: ...
[INFO] 저장 경로: log/db_log_backup/2026/12/04
```

출력된 Job ID와 저장 경로를 확인하고 Object Storage 콘솔에서 실제 로그 객체가 저장됐는지 확인한다.

## cron으로 매일 실행

### 1. 서버 시간 및 cron 서비스 확인

```bash
date
timedatectl
systemctl status crond
```

cron 서비스가 실행되고 있지 않다면 다음 명령으로 활성화한다.

```bash
sudo systemctl enable --now crond
```

### 2. cron 등록

```bash
crontab -e
```

매일 02:00에 실행하려면 아래 한 줄을 추가한다.

```cron
0 2 * * * /bin/bash /home/rocky/rds-mysql-log-backup/rds_mysql_log_backup.sh >> /home/rocky/rds-mysql-log-backup/backup.log 2>&1
```

실행 시각은 서버의 cron 시간대 기준이며, Object Storage의 날짜별 저장 경로는 한국 시간(Asia/Seoul)을 기준으로 생성한다.

### 3. 등록 내용 확인

```bash
crontab -l
```

### 4. 실행 로그 확인

```bash
tail -n 50 /home/rocky/rds-mysql-log-backup/backup.log
```

실시간으로 실행 로그를 확인하려면 다음 명령을 사용한다.

```bash
tail -f /home/rocky/rds-mysql-log-backup/backup.log
```

매일 실행할 때 새 토큰을 발급받아 당일 날짜 경로로 로그 내보내기를 요청한다.

## 주의사항

- General Log와 Audit Log는 RDS에서 사전에 활성화되어 있어야 수집할 수 있다.
- 조회 응답에 포함된 백업 대상 로그를 모두 내보내므로 이전에 백업한 로그가 중복 저장될 수 있다.
- 로테이션이 완료된 로그만 선택하는 기능은 포함되어 있지 않다.
- Binary Log는 `mysql-bin.숫자` 형식의 파일만 선택한다.
- 내보내기 작업의 완료 상태를 자동으로 확인하는 기능은 포함되어 있지 않다.
- 실제 운영 환경에 적용하기 전에 수동 실행을 통해 API 호출 및 Object Storage 저장 여부를 확인한다.
- 인증정보가 포함된 `.env` 파일은 외부에 공개하지 않는다.
- General Log를 활성화하면 로그 저장 용량 및 DB 부하가 증가할 수 있으므로 주기적으로 확인한다.
- `backup.log`는 자동 삭제되지 않으므로 장기간 운영 시 logrotate 등의 로그 관리 설정을 권장한다.

## 참고 문서

- [NHN Cloud 공공 RDS for MySQL API v4.0](https://docs.gov-nhncloud.com/ko/Database/RDS%20for%20MySQL/ko/api-guide-v4.0-gov/)
- [NHN Cloud 공공 User Access Key 토큰 발급](https://docs.gov-nhncloud.com/ko/nhncloud/ko/public-api/user-access-key-token-gov/)
