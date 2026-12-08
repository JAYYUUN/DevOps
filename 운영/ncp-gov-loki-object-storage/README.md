# NCP 공공 NKS에서 Loki 로그를 Object Storage에 저장하기

NCP 공공 수도권의 `logging` 네임스페이스에 **Loki 3.7.9 단일 Pod**를 배포합니다. 기존 Alloy가 수집한 Kubernetes Pod 로그를 Loki가 받아 NCP 공공 Object Storage에 저장합니다.

## 1. 저장 및 조회 원리

- **수집** — Alloy가 Kubernetes Pod 로그를 읽고 Loki의 `/loki/api/v1/push`로 전송합니다. [Alloy 로그 수집](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.source.kubernetes/) · [Loki로 전송](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.write/)
- **저장** — Loki가 로그를 압축 청크로 묶고, 필요한 청크를 찾을 수 있도록 TSDB 인덱스를 만듭니다. `store: tsdb`, `schema: v13`, `object_store: s3` 설정으로 둘 다 버킷에 저장합니다. `/loki`에 마운트한 10Gi PVC는 WAL, 인덱스 캐시, Compactor 작업 공간에 사용합니다. [Loki 저장 구조](https://grafana.com/docs/loki/latest/operations/storage/) · [WAL](https://grafana.com/docs/loki/latest/operations/storage/wal/)
- **조회** — Grafana에서 라벨과 시간 범위로 검색하면 Loki가 인덱스로 청크를 찾아 원문을 반환합니다. 버킷의 `fake/`에는 압축 청크가, `index/`에는 TSDB 인덱스가 저장됩니다. `fake`는 `auth_enabled: false`일 때 쓰는 테넌트 ID입니다. [Grafana Loki 데이터소스](https://grafana.com/docs/grafana/latest/datasources/loki/) · [Loki 테넌트 설정](https://grafana.com/docs/loki/latest/operations/multi-tenancy/)

## 2. 설정 파일과 입력값

| 파일 | 역할 | 확인하거나 입력할 값 |
| --- | --- | --- |
| [loki-s3-settings.yaml](loki-s3-settings.yaml) | 버킷 연결 설정 | `LOKI_S3_BUCKET`에 미리 생성한 버킷 이름 입력. 수도권은 `LOKI_S3_ENDPOINT=kr.object.private.gov-ncloudstorage.com`, `LOKI_S3_REGION=gov-standard` |
| [loki-s3-credentials.yaml](loki-s3-credentials.yaml) | 인증키 Secret | `LOKI_S3_ACCESS_KEY_ID`, `LOKI_S3_SECRET_ACCESS_KEY`에 버킷 목록 조회와 객체 읽기·쓰기가 가능한 NCP 공공 API 인증키 입력 |
| [loki-ncp-gov-install.yaml](loki-ncp-gov-install.yaml) | Loki 설정, PVC, Deployment, Service | 기본값은 `logging`, `nks-block-storage`, `10Gi`, `grafana/loki:3.7.9` |

엔드포인트에는 호스트 이름만 넣습니다. 설치 YAML에서 HTTPS와 S3 경로 방식(`s3forcepathstyle: true`)을 설정합니다. 남부권은 `krs.object.private.gov-ncloudstorage.com`과 `gov2-standard`를 함께 사용합니다. 실제 인증키를 넣은 YAML은 Git에 올리지 않습니다. [NCP 공공 사설 엔드포인트](https://guide-gov.ncloud-docs.com/docs/object-storage-data-migration) · [NCP 공공 Object Storage API](https://api-gov.ncloud-docs.com/docs/storage-objectstorage)

## 3. 배포 및 연결

버킷 이름과 인증키를 입력한 뒤 적용합니다.

```bash
kubectl get namespace logging
kubectl get storageclass nks-block-storage

kubectl apply -f loki-s3-settings.yaml -f loki-s3-credentials.yaml
kubectl apply -f loki-ncp-gov-install.yaml
kubectl -n logging rollout status deployment/loki --timeout=180s
kubectl -n logging get pod,pvc,svc
```

Loki Pod가 `Ready`, PVC가 `Bound`이고, Service 포트가 `3100`인지 확인합니다. 이후 Alloy와 Grafana에 아래 주소를 사용합니다. 이미 같은 주소를 사용 중이면 그대로 두면 됩니다.

| 설정 위치 | URL |
| --- | --- |
| Alloy `loki.write`의 `endpoint.url` | `http://loki.logging.svc.cluster.local:3100/loki/api/v1/push` |
| Grafana Loki 데이터소스 | `http://loki.logging.svc.cluster.local:3100` |

Alloy는 기존 `loki.write` 블록의 이름과 `forward_to` 연결을 유지하고 URL만 확인합니다. Helm으로 관리 중이면 원본 values를 수정해 반영합니다.

## 4. 저장 검증

1. **새 로그를 만들고 Grafana Explore에서 조회합니다.** 테스트 앱은 시작할 때 `Spring Boot app running`을 출력하므로 테스트 Deployment를 재시작한 뒤 아래 쿼리로 확인합니다.

   ```logql
   {namespace="logging", pod=~"springboot-app-.*"} |= "Spring Boot app running"
   ```

2. **버킷에서 새 청크를 확인합니다.** NCP 콘솔에서 버킷의 `fake/` 아래에 새 객체가 생성됐는지 확인합니다. Loki가 아직 청크를 플러시하지 않았다면 Grafana에는 로그가 보여도 버킷에는 객체가 없을 수 있습니다.
3. **저장소에서 읽었는지 확인합니다.** 이번 테스트에서 Loki 조회 API는 `totalChunksDownloaded: 1`, `headChunkLines: 0`, `decompressedLines: 1`을 반환했습니다. NCP Object Storage의 청크에서 Spring 로그 1줄을 읽은 결과입니다. [Loki 조회 통계](https://grafana.com/docs/loki/latest/reference/loki-http-api/#statistics)

## 5. 운영 시 확인할 사항

- **설정 변경** — ConfigMap이나 Secret을 다시 적용한 뒤 `kubectl -n logging rollout restart deployment/loki`를 실행해 변경값을 반영합니다.
- **복구** — 기존 로그를 조회하려면 버킷의 청크와 인덱스, 기존 `schema_config`와 테넌트 설정이 필요합니다. 스키마 시작 날짜와 인덱스 접두사도 유지합니다. [Loki 스키마 구성](https://grafana.com/docs/loki/latest/operations/storage/schema/)
- **보존 기간** — 이 예제는 자동 삭제를 설정하지 않았습니다. 기간을 정해 삭제하려면 Loki Compactor의 보존 설정과 버킷 삭제 권한을 함께 설정합니다. [Loki 로그 보존 정책](https://grafana.com/docs/loki/latest/operations/storage/retention/)
