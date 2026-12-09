# NCP 공공 Object Storage 버킷 복사

Bastion에서 A와 B의 오브젝트 목록을 비교하고, B에 없는 키만 NCP `PutObject (Copy)` API로 복사한다. 같은 이름과 경로가 B에 있으면 건너뛴다.

## 설정

Bastion에서 폴더를 열고 실행한다.

```bash
sudo apt install -y curl xmlstarlet
install -m 600 ncp_object_copy.env.example ncp_object_copy.env
vi ncp_object_copy.env
```

| 설정 | 입력값 |
|---|---|
| `SOURCE_BUCKET` | 원본 A 버킷 이름 |
| `DESTINATION_BUCKET` | 대상 B 버킷 이름 |
| `NCP_ACCESS_KEY_ID` | NCP 공공 API Access Key ID |
| `NCP_SECRET_ACCESS_KEY` | NCP 공공 API Secret Key |
| `NCP_ENDPOINT` | 수도권 사설 엔드포인트 `https://kr.object.private.gov-ncloudstorage.com` |
| `NCP_REGION` | 수도권 리전 `gov-standard` |

키에는 A 목록 조회·읽기와 B 목록 조회·쓰기 권한이 필요하다.

## 실행

```bash
bash -n ncp_object_copy.sh
bash ncp_object_copy.sh --dry-run
bash ncp_object_copy.sh
```

B가 비어 있으면 첫 실행에서 A 전체를 복사한다. A에 새 파일 2개를 추가하고 같은 명령을 실행했을 때 `copied=2 failed=0`인지 확인한다. 마지막 미리보기에서 `pending=0`이면 완료다.
