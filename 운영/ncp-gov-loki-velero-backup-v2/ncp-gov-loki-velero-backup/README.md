# NCP 공공 NKS — Loki PVC Object Storage 백업

## 1. 목적 및 원리

Loki가 NCP Block Storage에 저장한 로그 파일을 Velero File System Backup(FSB)으로 NCP 공공 Object Storage에 정기 백업한다. 실시간 이중 저장이나 로그 원문 아카이빙이 아니라 복구용 파일 백업이다.

```text
Spring Boot / Kubernetes logs -> Alloy -> Loki
                                          |
                               PVC -> CSI PV -> Block Storage
                                          |
                              Node Agent / Kopia (FSB)
                                          |
                              NCP Object Storage (S3 API)
```

- CSI: PVC 요청을 받아 NCP 블록 스토리지와 PV를 동적으로 생성하고 Pod에 마운트한다.
- Velero Server(Deployment): Backup/Schedule/Restore 리소스와 백업 메타데이터를 관리한다.
- Node Agent(DaemonSet): Loki가 실행되는 노드에서 마운트된 볼륨 파일을 읽는다.
- Kopia: 파일을 청크 단위로 백업하고 중복 데이터를 제거한다. 각 복구 지점은 전체 파일 복구에 사용할 수 있다.
- AWS Plugin: S3 호환 Object Storage 연동에 사용한다. AWS 계정은 필요 없다.
- hostPath PV는 FSB 미지원이다. PVC를 사용하더라도 PV의 실제 유형이 hostPath이면 안 된다. local PV는 지원하지만 노드에 종속된다. 이 프로젝트는 CSI 파일시스템 볼륨을 사용한다.

## 2. 파일 구성

| 파일 | 역할 |
|---|---|
| values.yaml | Velero Helm 설치 설정 |
| credentials-velero.example | NCP API 인증키 입력 양식 |
| loki-pvc.yaml | NCP CSI 50Gi PVC 생성 |
| loki-deployment-patch.yaml | 기존 Loki Deployment에 백업 Annotation 추가 |
| loki-backup.yaml | 수동 백업 테스트 |
| loki-backup-schedule.yaml | 매시간 자동 백업 |
| .gitignore | 실제 인증키 파일 제외 |

## 3. 환경별 변경값 (설치 전 필독)

| 파일/위치 | 설정 | 기준값 / 변경 기준 |
|---|---|---|
| values.yaml | bucket | YOUR_BUCKET_NAME → 실제 버킷명 |
| values.yaml | prefix | velero (버킷 내 경로) |
| values.yaml | s3Url | https://kr.object.private.gov-ncloudstorage.com (이번 공공 수도권 환경에서 성공) |
| values.yaml | region | gov-standard (이번 환경 기준) |
| values.yaml | s3ForcePathStyle | 문자열 "true" |
| values.yaml | checksumAlgorithm | 빈 문자열 (S3 호환 설정) |
| values.yaml | uploaderType | kopia |
| values.yaml | deployNodeAgent | true (필수) |
| values.yaml | nodeAgent.podVolumePath | /var/lib/kubelet/pods (실제 kubelet 경로 확인) |
| values.yaml | existingSecret | cloud-credentials (Secret 이름과 일치) |
| credentials-velero | aws_access_key_id / aws_secret_access_key | NCP API 인증키 |
| loki-pvc.yaml | namespace / name | logging / loki-pvc (Deployment 참조와 일치) |
| loki-pvc.yaml | storageClassName | nks-block-storage (실제 SC 확인) |
| loki-pvc.yaml | storage | 50Gi (필요 용량) |
| patch YAML | backup.velero.io/backup-volumes | storage (PVC 이름이 아닌 Pod의 volumes[].name) |
| Backup/Schedule | includedNamespaces | logging (Loki namespace) |
| Backup/Schedule | storageLocation | default (BSL 이름) |
| Backup/Schedule | ttl | 720h0m0s (30일) |
| Schedule | schedule | 0 * * * * (매시간 정각) |

버전 기준: Helm chart 12.2.5, Velero v1.18.2, AWS Plugin v1.14.3 예시. 실제 성공한 설치의 플러그인 태그는 별도 확인 필요. 설치 전 공식 호환표와 chart values를 확인한다. 이 저장소의 YAML은 실환경 재실행 검증을 하지 않았다.

## 4. NKS 및 Loki 스토리지 준비

NCP 공공 콘솔에서 NKS 클러스터의 Block Storage CSI Add-on을 설치한다. 이번 NKS v1.36.7 환경은 설치 전 SC/CSIDriver가 없었다.

```bash
kubectl get storageclass
kubectl get csidrivers
```

기준 출력: nks-block-storage / blk.csi.ncloud.com / Delete / WaitForFirstConsumer / 확장 true.

기존 Loki가 있다면 먼저 PV 유형과 Deployment 설정을 확인한다.

```bash
kubectl get pvc -n logging
kubectl get pv -o yaml
kubectl get deployment loki -n logging -o yaml > loki-deployment-backup.yaml
```

기존 hostPath PVC를 교체할 경우 **기존 로그를 보존해야 하면 별도 백업 및 데이터 이전부터 수행**한다. 새 CSI PVC에는 기존 데이터가 자동 이전되지 않는다. 아래는 기존 데이터가 필요 없는 테스트 환경에서만 수행한다. 기존 PV 이름이 loki-pv인지, Retain인지 먼저 확인한다.

```bash
kubectl scale deployment loki -n logging --replicas=0
kubectl get pods -n logging
# Loki Pod 종료 확인 후 실행
kubectl delete pvc loki-pvc -n logging
kubectl delete pv loki-pv
```

기존 Deployment, Service, ConfigMap은 유지한다. 신규 Loki 설치는 별도로 준비해야 한다. 기존 Deployment가 없다면 기존 배포 매니페스트로 먼저 복원한다.

```bash
kubectl apply -f loki-pvc.yaml
kubectl patch deployment loki -n logging --type=merge --patch-file loki-deployment-patch.yaml
kubectl scale deployment loki -n logging --replicas=1
kubectl get pods,pvc -n logging
kubectl get pv
```

Deployment의 volumes에 name: storage, persistentVolumeClaim.claimName: loki-pvc가 있어야 한다. volumeMounts의 mountPath는 Loki 설정의 저장 경로와 일치해야 한다(이번 환경 /loki). 단일 Loki는 Recreate 배포 전략을 권장한다. 필요 시 fsGroup: 10001 등 이미지에 맞는 권한을 설정한다.

WaitForFirstConsumer 때문에 Pod 생성 전 PVC Pending은 정상이다. 최종 Pod Running, PVC/PV Bound를 확인한다. Delete 정책은 PVC 삭제 시 실제 블록 스토리지도 삭제할 수 있으므로 운영에서는 Retain을 검토한다.

## 5. Object Storage 및 인증 준비

공공 Object Storage 버킷을 먼저 생성한다. API 키에 버킷 목록/객체 조회, 읽기, 쓰기, 삭제 및 멀티파트 업로드 권한이 필요하다. Velero Server와 Node Agent에서 Private Endpoint로 DNS 및 HTTPS 443 통신이 가능해야 한다.

```bash
cp credentials-velero.example credentials-velero
chmod 600 credentials-velero
vi credentials-velero
kubectl create namespace velero --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic cloud-credentials -n velero \
  --from-file=cloud=./credentials-velero \
  --dry-run=client -o yaml | kubectl apply -f -
```

선택: AWS CLI가 설치되어 있다면 인증 및 endpoint를 확인한다.

```bash
AWS_SHARED_CREDENTIALS_FILE="$PWD/credentials-velero" AWS_PROFILE=default \
aws s3api list-objects-v2 --bucket YOUR_BUCKET_NAME --region gov-standard \
  --endpoint-url https://kr.object.private.gov-ncloudstorage.com
```

이번 환경에서 Public Endpoint는 403 AccessDenied였고 Private Endpoint로 변경하니 성공했다. 다른 환경의 403은 키/권한/버킷/접근 정책도 확인한다. 실제 인증키는 Git에 커밋하지 않는다.

## 6. Velero Helm 설치

```bash
helm repo add vmware-tanzu https://vmware-tanzu.github.io/helm-charts
helm repo update
helm show values vmware-tanzu/velero --version 12.2.5
# values.yaml의 bucket 등 변경 후 실행
helm upgrade --install velero vmware-tanzu/velero \
  --namespace velero --create-namespace --version 12.2.5 -f values.yaml
kubectl get pods -n velero -o wide
kubectl get daemonset -n velero
kubectl get backupstoragelocations -n velero
```

BSL Available, Velero Server Running, Loki 노드의 Node Agent Running을 확인한다. Node Agent의 hostPath 마운트 및 보안 정책 허용이 필요하다. snapshotsEnabled: false는 블록 스냅샷 대신 FSB를 사용하기 위한 설정이다.

## 7. 수동 백업 및 검증

```bash
kubectl get pods -n logging -l app=loki -o wide
kubectl get deployment loki -n logging -o jsonpath='{.spec.template.metadata.annotations.backup\.velero\.io/backup-volumes}{"\n"}'
kubectl exec -n logging deployment/loki -- du -ah /loki
kubectl apply -f loki-backup.yaml
kubectl get podvolumebackups -n velero -w
# Ctrl+C 후
kubectl describe podvolumebackups -n velero
kubectl describe backup loki-backup-test -n velero
kubectl get backuprepositories -n velero
```

같은 이름의 Backup은 재실행되지 않으므로 재시험 시 metadata.name을 변경한다. includedNamespaces: logging은 해당 namespace의 Kubernetes 리소스 전체를 백업하며, defaultVolumesToFsBackup: false이므로 Annotation으로 지정된 볼륨만 FSB 대상이 된다(다른 Pod에 Annotation이 있다면 그것도 대상).

실제 성공 사례: PodVolumeBackup Completed, Volume storage, PVC loki-pvc, uploader kopia, Bytes Done/Total Bytes 253, Snapshot ID 생성. 이는 파일 백업 성공 증거이지만 실제 로그 전체의 백업이나 복구 성공 증거는 아니다.

Object Storage 경로:

```text
<bucket>/velero/backups/<backup-name>/  # 리소스/메타데이터/Velero 작업 로그
<bucket>/velero/kopia/logging/         # Kopia 파일 백업 저장소
```

Kopia 객체는 원본 로그 파일 그대로가 아니다. 직접 삭제하거나 일반 로그 파일처럼 열지 않는다. Loki WAL이 꺼져 있거나 Chunk가 메모리에 남아 있으면 FSB에 포함되지 않는다. 테스트에서 로그를 발생시킨 후 디스크 기록을 확인하거나 /flush를 사용한다.

```bash
kubectl port-forward -n logging svc/loki 3100:3100
# 다른 터미널
curl -f -X POST http://localhost:3100/flush
```

FSB는 실행 중인 파일을 읽으므로 애플리케이션 일관성을 보장하지 않는다. 운영에서는 WAL, flush/백업 훅, 쓰기 제어 및 복구 검증을 설계한다.

## 8. 자동 백업

```bash
kubectl apply -f loki-backup-schedule.yaml
kubectl get schedules -n velero
kubectl get backups -n velero
```

매시간 정각, 30일 보관 예시다. 시간대가 중요하면 Velero 스케줄 시간대 설정을 확인한다. TTL은 Velero가 관리하며 Object Storage 수명주기로 Kopia 객체를 임의 삭제하면 다른 복구 지점까지 손상될 수 있다. 증분/중복 제거 방식이므로 매번 50Gi 전체를 전송하는 것은 아니다.

## 9. 복구 테스트 (운영 PVC에 덮어쓰지 않기)

Velero CLI가 설치되어 있다면 별도 테스트 namespace로 복구한다. CSI StorageClass가 대상 클러스터에 존재하고 충분한 용량이 있어야 한다. 원본 namespace 전체 리소스가 복구될 수 있으므로 Alloy 등 중복 실행에 주의하고 격리된 테스트 클러스터를 권장한다.

```bash
velero restore create loki-restore-test --from-backup loki-backup-test \
  --namespace-mappings logging:logging-restore --wait
velero restore describe loki-restore-test --details
kubectl get podvolumerestores -n velero
kubectl get pods,pvc -n logging-restore
```

PodVolumeRestore Completed, PVC Bound, Loki /ready 및 실제 로그 쿼리 결과를 검증한다. 이 복구 절차는 아직 실환경 검증되지 않았다.

## 10. 장애 대응

| 증상 | 확인 사항 |
|---|---|
| BSL Unavailable / 403 | Private Endpoint, 키, 버킷, 접근 권한, DNS/443 |
| PVC Pending | CSI Add-on, SC, Pod 스케줄링, PVC Events |
| PVB 없음 | PV hostPath 여부, Annotation 오타, Pod 실행 상태, 백업 대상 |
| PVB Failed | Node Agent, kubelet 경로, Repository Ready, 권한 |
| 백업 용량이 작음 | /loki 실제 파일, Chunk flush, WAL 설정 |
| Loki Permission denied | 볼륨 권한, fsGroup, 이미지 UID/GID |

```bash
kubectl get pods -n velero -o wide
# 실제 velero 서버 Pod 이름을 지정 (deployment/velero가 node-agent를 선택한 사례 있음)
kubectl logs -n velero <velero-server-pod> -c velero --since=30m
kubectl logs -n velero <node-agent-pod> -c node-agent --since=30m
kubectl describe backuprepository logging-default-kopia -n velero
```

참고 문서: [Velero FSB](https://velero.io/docs/v1.18/file-system-backup/), [AWS Plugin](https://github.com/vmware-tanzu/velero-plugin-for-aws), [NCP 공공 CSI](https://guide-gov.ncloud-docs.com/docs/k8s-k8suse-bscsi).
