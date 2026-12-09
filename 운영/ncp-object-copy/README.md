# NCP 공공 Object Storage 버킷 간 복사

NCP 공공 수도권에서 Bastion을 통해 원본 버킷 A의 오브젝트를 대상 버킷 B로 복사하는 Bash 스크립트다. B가 비어 있으면 처음에 A의 오브젝트를 모두 복사한다. 이후 A에 파일을 추가하고 같은 명령을 실행하면 B에 아직 없는 오브젝트만 복사한다.

## 복사 방식

1. Bastion에서 A와 B 각각에 `ListObjectsV2`를 호출해 오브젝트 키 목록을 읽는다.
2. A에는 있고 B에는 없는 키를 고른다. 예를 들어 `logs/2026/app.log` 전체가 하나의 키다.
3. 선택한 키마다 NCP의 `PutObject (Copy)`를 호출해 B에 같은 키로 저장한다. Bastion은 API 요청을 보내고, 오브젝트 데이터는 Object Storage에서 복사된다.

기존 키의 내용이나 수정 시간은 비교하지 않는다. 따라서 A에서 기존 키에 새 내용을 올려도 B에 같은 키가 있으면 건너뛴다. A에서 파일을 삭제해도 B의 복사본은 남는다.

## 1. Bastion 준비

`ncp_object_copy.sh`와 `ncp_object_copy.env.example`을 Bastion의 같은 디렉터리에 둔다. Ubuntu에서 필요한 패키지는 `curl`과 `xmlstarlet`이다. `curl`은 NCP API 요청에 서명하고 `xmlstarlet`은 XML 응답을 읽는다. Bash 버전은 Python, pip, AWS CLI 없이 실행된다.

```bash
cd /home1/ncloud/ncp-object-copy
sudo apt install -y curl xmlstarlet
```

최초 설정 시 템플릿을 복사하고 실제 값을 입력한다. 이미 사용 중인 `ncp_object_copy.env`가 있으면 기존 설정 파일을 편집한다.

```bash
install -m 600 ncp_object_copy.env.example ncp_object_copy.env
vi ncp_object_copy.env
```

## 2. 설정값 입력

공공 **수도권 사설 엔드포인트**를 사용하는 경우 앞의 네 값만 바꾼다. 버킷명에는 `s3://`나 폴더 경로를 붙이지 않는다.

| 항목 | 넣을 값 |
| --- | --- |
| `SOURCE_BUCKET` | 읽어 올 원본 A 버킷 이름 |
| `DESTINATION_BUCKET` | 복사본을 쓸 대상 B 버킷 이름 |
| `NCP_ACCESS_KEY_ID` | NCP 공공 콘솔에서 발급한 API Access Key ID |
| `NCP_SECRET_ACCESS_KEY` | 위 Access Key ID에 대응하는 Secret Key |
| `NCP_ENDPOINT` | `https://kr.object.private.gov-ncloudstorage.com` |
| `NCP_REGION` | `gov-standard` |

인증키에는 **A의 목록 조회·오브젝트 읽기**와 **B의 목록 조회·오브젝트 쓰기** 권한이 필요하다. 실제 키가 들어 있는 `ncp_object_copy.env`는 Bastion에 두고, 공유할 때는 `.env.example`을 사용한다.

## 3. 최초 복사 확인

```bash
bash -n ncp_object_copy.sh
bash ncp_object_copy.sh --dry-run
bash ncp_object_copy.sh
```

`--dry-run`은 복사 예정 키를 출력한다. A에 253개가 있고 B가 비어 있다면 `A=253 B=0 skipped=0 pending=253`이 나온다. 실제 복사 결과는 `copied=253 failed=0`으로 확인한다.

| 출력 항목 | 의미 |
| --- | --- |
| `A`, `B` | 실행 시작 때 조회한 각 버킷의 오브젝트 수 |
| `skipped` | B에 같은 키가 있어 건너뛴 수 |
| `pending` | 이번 실행에서 복사할 수 |
| `copied`, `failed` | 이번 실행에서 복사에 성공하거나 실패한 수 |

## 4. 새 파일만 복사되는지 확인

A의 기존 파일은 그대로 두고, 새 이름으로 파일 2개를 추가한 다음 같은 명령을 실행한다.

```bash
bash ncp_object_copy.sh --dry-run
bash ncp_object_copy.sh
bash ncp_object_copy.sh --dry-run
```

순서대로 **`pending=2` → `copied=2 failed=0` → `pending=0`**이면 실험 완료다. 필요하면 B 버킷 콘솔에서 새 파일 2개의 이름과 경로도 확인한다.

## 오류 확인

| 증상 | 확인할 내용 |
| --- | --- |
| `unexpected end of file` | 스크립트를 파일째 다시 옮긴 다음 `bash -n ncp_object_copy.sh`로 검사한다. |
| 목록은 조회되는데 복사에서 `AccessDenied` | A 오브젝트 읽기와 B 오브젝트 쓰기 권한을 확인한다. |
| `SignatureDoesNotMatch` | API 키 쌍, 리전, 엔드포인트를 확인한다. 특정 요청에서만 발생하면 오류가 난 단계와 키를 확인한다. |

[NCP 공공 Object Storage 개요](https://guide-gov.ncloud-docs.com/docs/storage-storage-6-1) · [ListObjectsV2](https://api-gov.ncloud-docs.com/docs/listobjectsv2) · [PutObject (Copy)](https://api-gov.ncloud-docs.com/docs/storage-objectstorage-copyobject)
