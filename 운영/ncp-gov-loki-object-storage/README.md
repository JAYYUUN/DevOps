# NCP 공공 NKS에서 Loki 로그를 Object Storage에 저장하기

NKS에서 이미 실행 중인 Alloy가 Kubernetes Pod 로그를 수집하고, 새로 배포하는 Loki가 청크와 인덱스를 NCP 공공 Object Storage에 저장하는 구성입니다. NCP 공공 **수도권**, `logging` 네임스페이스, Loki **3.7.9 단일 Pod**를 기준으로 작성했습니다.

## 1. 로그가 저장되고 조회되는 원리

1. **Alloy가 로그를 수집합니다.** 기존 Alloy는 `loki.source.kubernetes`로 Kubernetes API에서 Pod 로그를 읽고, `loki.write`로 Loki Service의 `/loki/api/v1/push`에 전송합니다. 이 구성에서 Spring 테스트 Pod의 로그도 같은 경로를 사용합니다. [Grafana Alloy의 Kubernetes 로그 수집](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.source.kubernetes/) · [Alloy 전송 설정](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.write/)
2. **Loki가 버킷에 저장합니다.** 같은 라벨 조합의 로그를 청크로 묶어 압축합니다. `store: tsdb`, `schema: v13`, `object_store: s3`로 설정하면 로그 청크와 TSDB 인덱스가 S3 호환 버킷에 저장됩니다. 인덱스에는 라벨과 해당 청크를 찾는 정보가 들어갑니다. [Loki 저장 구조](https://grafana.com/docs/loki/latest/operations/storage/) · [TSDB 인덱스](https://grafana.com/docs/loki/latest/operations/storage/tsdb/)
3. **Grafana가 Loki를 통해 조회합니다.** 사용자가 `namespace`, `pod`, 시간 범위로 조회하면 Loki가 인덱스를 바탕으로 필요한 청크를 찾아 원래 로그 메시지와 타임스탬프를 반환합니다. [Grafana의 Loki 데이터소스](https://grafana.com/docs/grafana/latest/datasources/loki/) · [Loki 조회 API](https://grafana.com/docs/loki/latest/reference/loki-http-api/)

버킷의 `fake/` 아래 16진수 이름의 경로에는 압축 청크가 있고, `index/`에는 TSDB 인덱스가 있습니다. `fake`는 `auth_enabled: false`의 단일 테넌트 ID입니다. 버킷 콘솔에서는 저장된 객체를 확인하고, 로그 원문은 Grafana Explore나 Loki API에서 조회합니다. [Loki 테넌트 설정](https://grafana.com/docs/loki/latest/operations/multi-tenancy/) · [Loki 저장 구조](https://grafana.com/docs/loki/latest/operations/storage/)

Loki Pod의 `/loki`에는 **10Gi PVC**를 연결합니다. 이 디스크는 장애 후 복구에 쓰이는 WAL, TSDB 인덱스 작업 파일과 캐시, Compactor 작업 공간에 사용합니다. 버킷의 청크와 인덱스는 Object Storage에 남습니다. [Loki WAL](https://grafana.com/docs/loki/latest/operations/storage/wal/) · [Loki 설정 레퍼런스](https://grafana.com/docs/loki/latest/reference/loki-config-ref/)

## 2. 파일 구성과 입력값

| 파일 | 역할 | 처음 적용할 때 입력할 값 |
| --- | --- | --- |
| [loki-s3-settings.yaml](loki-s3-settings.yaml) | 버킷 연결 설정 ConfigMap | `LOKI_S3_BUCKET`에 실제 버킷 이름 |
| [loki-s3-credentials.yaml](loki-s3-credentials.yaml) | NCP 공공 API 인증키 Secret | `LOKI_S3_ACCESS_KEY_ID`, `LOKI_S3_SECRET_ACCESS_KEY` |
| [loki-ncp-gov-install.yaml](loki-ncp-gov-install.yaml) | Loki 설정 ConfigMap, PVC, Deployment, ClusterIP Service | 현재 환경이 아래 기본값과 같으면 그대로 적용 |

### 필수 입력

- **버킷 이름**은 NCP 공공 콘솔에서 미리 생성한 이름을 입력합니다. 테스트에서 사용한 이름은 `loki-bucket`입니다. YAML의 `REPLACE_WITH_LOKI_BUCKET`을 바꾸고, 이름만 넣습니다. [NCP 공공 버킷 생성 가이드](https://guide-gov.ncloud-docs.com/docs/objectstorage-use-bucket)
- **인증키 두 값**은 해당 버킷에 접근 가능한 NCP 공공 API 인증키 쌍을 Secret의 `stringData`에 입력합니다. 버킷 목록 조회와 객체 읽기·쓰기 권한을 확인하세요. 실제 키를 넣은 YAML은 Git에 올리지 않습니다. [NCP 공공 Object Storage API와 인증키](https://api-gov.ncloud-docs.com/docs/storage-objectstorage) · [Loki 스토리지 권한](https://grafana.com/docs/loki/latest/operations/storage/)

### 환경에 따라 바꿀 값

| 항목 | 현재 기본값 | 변경할 때 |
| --- | --- | --- |
| `LOKI_S3_ENDPOINT` | `kr.object.private.gov-ncloudstorage.com` | 남부권 버킷이면 `krs.object.private.gov-ncloudstorage.com` |
| `LOKI_S3_REGION` | `gov-standard` | 남부권 버킷이면 `gov2-standard`. 엔드포인트도 함께 변경 |
| 네임스페이스 | `logging` | 세 파일의 모든 `metadata.namespace`와 Alloy·Grafana의 주소를 함께 수정 |
| StorageClass | `nks-block-storage` | `kubectl get storageclass`에서 확인한 실제 클래스 이름 |
| PVC 크기 | `10Gi` | WAL 및 작업 공간 요구량에 맞춰 조정 |
| Loki 이미지 | `grafana/loki:3.7.9` | 사용하는 이미지 레지스트리와 배포 버전에 맞춰 조정 |

엔드포인트는 호스트 이름으로 입력합니다. 설치 YAML의 `insecure: false`로 HTTPS를 사용하고, `s3forcepathstyle: true`로 요청 경로에 버킷 이름을 넣습니다. Deployment는 설정과 인증키를 환경변수로 전달하고, Loki는 `-config.expand-env=true`로 `loki.yaml`의 변수를 치환합니다. [NCP 공공 리전별 사설 엔드포인트](https://guide-gov.ncloud-docs.com/docs/object-storage-data-migration) · [NCP 공공 리전명](https://api-gov.ncloud-docs.com/docs/storage-objectstorage) · [Loki S3 설정과 환경변수](https://grafana.com/docs/loki/latest/reference/loki-config-ref/)

## 3. 적용 순서

### Loki 배포

세 YAML을 같은 디렉터리에 둡니다. `logging` 네임스페이스와 StorageClass를 확인한 뒤, 입력값을 채운 ConfigMap과 Secret을 먼저 적용합니다.

```bash
kubectl get namespace logging
kubectl get storageclass nks-block-storage

kubectl apply -f loki-s3-settings.yaml -f loki-s3-credentials.yaml
kubectl apply -f loki-ncp-gov-install.yaml
kubectl -n logging rollout status deployment/loki --timeout=180s
kubectl -n logging get pod,pvc,svc
```

확인할 상태는 Loki Pod `Ready`, PVC `Bound`, Loki Service 포트 `3100`입니다. 버킷 쓰기는 아래 검증 절차에서 확인합니다.

### 기존 Alloy의 전송 주소 변경

Loki가 준비되면 Alloy의 기존 `loki.write` 블록에서 `endpoint.url`을 바꿉니다. 테스트 환경에서 사용한 ConfigMap은 `logging/alloy-config`이고 설정 키는 `data.config.alloy`였습니다. Helm으로 관리 중이면 Alloy의 원본 values 파일에서 변경한 뒤 해당 릴리스에 반영하세요. [Alloy의 Kubernetes 설정 관리](https://grafana.com/docs/alloy/latest/configure/kubernetes/)

```alloy
loki.write "loki" {
  endpoint {
    url = "http://loki.logging.svc.cluster.local:3100/loki/api/v1/push"
  }
}
```

기존 `loki.write` 블록 이름과 `forward_to` 연결은 유지합니다. ConfigMap을 직접 변경했고 Alloy가 자동으로 설정을 다시 읽지 않으면 `kubectl -n logging rollout restart daemonset/alloy`를 실행합니다. Grafana의 Loki 데이터소스에는 기본 URL인 `http://loki.logging.svc.cluster.local:3100`을 사용합니다.

## 4. 수집과 버킷 저장 검증

1. **새 로그를 발생시킵니다.** 실제 앱이라면 로그를 남기는 요청을 보냅니다. 이번 환경의 `springboot-app`은 시작할 때 `Spring Boot app running`을 출력하는 테스트 Pod였습니다. 재시작 가능한 테스트 환경에서 Deployment를 재시작해 새 로그를 만들었습니다.
2. **Grafana Explore에서 확인합니다.** Loki 데이터소스를 선택하고 로그 시각을 포함하는 범위로 조회합니다.

   ```logql
   {namespace="logging", pod=~"springboot-app-.*"} |= "Spring Boot app running"
   ```

3. **NCP 콘솔에서 객체가 생겼는지 확인합니다.** Object Storage → Bucket Management → 사용한 버킷 → `fake/` 하위 경로에서 테스트 이후 생성되거나 수정된 청크 객체를 확인합니다. Loki가 청크를 플러시할 때까지 시간이 걸릴 수 있습니다. [NCP 공공 콘솔에서 업로드 확인](https://guide-gov.ncloud-docs.com/docs/object-storage-data-migration)
4. **정확히 어느 경로에서 읽었는지 확인합니다.** Loki 조회 API의 `stats`를 보면 메모리에서 읽은 줄과 저장소에서 받은 청크를 구분할 수 있습니다. 이번 테스트에서는 최종 조회가 Spring 로그 1줄을 반환했고, `ingester.store.totalChunksDownloaded: 1`, `ingester.store.chunk.headChunkLines: 0`, `ingester.store.chunk.decompressedLines: 1`이었습니다. 설정된 NCP Object Storage에서 청크를 읽어 로그를 반환한 결과입니다. [Loki 조회 통계](https://grafana.com/docs/loki/latest/reference/loki-http-api/#statistics)

| 증상 | 먼저 확인할 항목 |
| --- | --- |
| Loki Pod가 준비되지 않음 | `kubectl -n logging describe pod <LOKI_POD>`로 PVC 바인딩, Secret 및 ConfigMap 참조 확인 |
| 새 로그가 조회되지 않음 | `kubectl -n logging logs ds/alloy --since=10m`으로 전송 오류 확인. Alloy의 전송 주소, Grafana 시간 범위, Pod 라벨 확인 |
| 로그는 조회되는데 버킷에 새 객체가 보이지 않음 | 청크가 플러시됐는지 확인. `kubectl -n logging logs deploy/loki --since=10m`에서 버킷 이름, 권한, 엔드포인트 관련 오류 확인 |

## 5. 설정 변경과 복구

- **설정 적용**에서 ConfigMap 또는 Secret의 값을 바꾼 경우 해당 YAML을 다시 적용한 뒤 `kubectl -n logging rollout restart deployment/loki`로 Pod가 새 환경변수를 읽게 합니다.
- **Pod 또는 Deployment 복구** 시 저장된 로그를 다시 조회하려면 기존 버킷의 **청크와 인덱스**, 동일한 `schema_config`와 테넌트 설정이 필요합니다. 기존 로그가 들어 있는 버킷과 스키마의 시작 날짜·인덱스 접두사를 복구 시점에 함께 확인하세요. [Loki 스키마 구성](https://grafana.com/docs/loki/latest/operations/storage/schema/)
- **로그 보존 기간**은 이 예제에서 별도로 설정하지 않았습니다. 기간에 따라 자동 삭제하려면 Loki Compactor의 보존 설정과 버킷 권한을 맞춰야 합니다. [Loki 로그 보존 정책](https://grafana.com/docs/loki/latest/operations/storage/retention/)
