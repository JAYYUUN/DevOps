# NCP 공공 NKS - Velero를 활용한 Loki PVC 백업

## 1. 구축 목적

Loki가 Block Storage에 저장한 로그 데이터를 Velero를 통해 NCP 공공
Object Storage에 정기적으로 백업한다.

장애 발생 시 데이터를 복구하기 위한 백업 구성이다.

## 2. Velero란?

Velero는 Kubernetes 리소스와 볼륨 데이터를 백업하고 복구하는
오픈소스 솔루션이다.

볼륨 데이터 백업 방식은 크게 두 가지로 구분된다.

- Volume Snapshot: 스토리지의 스냅샷 기능을 이용한 백업
- File System Backup(FSB): Pod에 마운트된 볼륨 내부의 파일을 직접 백업

이번 구성에서는 File System Backup 방식을 사용한다.

### 주요 구성 요소

| 구성 요소 | 설명 |
|---|---|
| Velero Server | Deployment로 실행되며 백업, 복구, 스케줄 관리 |
| Node Agent | DaemonSet으로 실행되며 각 워커 노드에서 볼륨 내부 파일을 읽어 백업 |
| Kopia | 파일 백업 및 복구 처리, 중복 데이터 제거 |
| AWS Plugin | S3 호환 Object Storage 연동 |
| BackupStorageLocation | Object Storage 주소, 버킷 등 백업 저장소 정보 관리 |
| PodVolumeBackup | 실제 볼륨 백업 작업 및 진행 상태 관리 |

NCP Object Storage는 S3 호환 API를 제공하므로 AWS Plugin을 사용한다.
AWS 계정이나 AWS S3는 필요하지 않다.

## 3. 전체 구성 및 동작 원리

```text
Application / Kubernetes Logs
              |
              v
         Grafana Alloy
              |
              v
             Loki
              |
         PVC / CSI PV
              |
              v
       NCP Block Storage
              |
              | 파일시스템 백업
              v
    Velero Node Agent / Kopia
              |
              | S3 API / HTTPS 443
              v
      NCP Object Storage
```

1. Alloy가 로그를 수집하여 Loki로 전송한다.
2. Loki는 PVC에 연결된 Block Storage에 로그 데이터를 저장한다.
3. 백업 요청 또는 설정된 스케줄에 따라 Velero가 백업을 시작한다.
4. Velero는 Pod의 Annotation을 확인하여 백업 대상 볼륨을 식별한다.
5. 해당 워커 노드의 Node Agent가 볼륨 내부 파일을 읽는다.
6. Kopia를 통해 Object Storage에 데이터를 백업한다.

Kopia는 중복 데이터를 제거하므로 매번 전체 데이터를 다시 전송하지 않아도 된다.

## 4. 필수 조건

- NCP Object Storage 버킷 생성
- Object Storage 접근 권한이 있는 Access Key / Secret Key
- Object Storage Endpoint로 HTTPS 443 통신 가능 (접근제어 설정을 했을 경우, Private 앤드포인트로만 접근 가능함.)
- NKS Block Storage CSI Add-on 설치
- Velero Node Agent 활성화
- Loki Pod의 백업 대상 Volume Annotation 설정

### 스토리지 유형 주의사항

Velero FSB는 hostPath 유형의 볼륨에 대한 백업을 지원하지 않는다.

| PV 유형 | FSB 지원 |
|---|---|
| hostPath | X |
| Local PV | O |
| CSI Block Storage | O |
| NFS | O |

PVC를 사용하더라도 실제 PV 유형이 hostPath이면 백업할 수 없다.

이번 환경에서는 hostPath 기반 PV를 CSI Block Storage 기반 PV로
변경한 후 정상적으로 백업에 성공하였다.

## 5. 파일 구성

| 파일 | 용도 |
|---|---|
| values.yaml | Velero Helm 설치 및 Object Storage 연동 설정 |
| credentials-velero.example | NCP API 인증키 입력 양식 |
| loki-pvc.yaml | CSI Block Storage 동적 프로비저닝 |
| loki-deployment-patch.yaml | Loki 백업 대상 볼륨 지정 |
| loki-backup.yaml | 수동 백업 |
| loki-backup-schedule.yaml | 자동 백업 |
| .gitignore | 인증키 파일 Git 업로드 방지 |

## 6. 사용자 환경에 맞게 변경할 설정

### 6.1. values.yaml

| 설정 | 기준값 | 설명 |
|---|---|---|
| bucket | YOUR_BUCKET_NAME | 실제 Object Storage 버킷명으로 변경 |
| prefix | velero | 버킷 내부 백업 저장 경로 |
| s3Url | https://kr.object.private.gov-ncloudstorage.com | NCP 공공 Object Storage Private Endpoint |
| region | gov-standard | Object Storage Region |
| s3ForcePathStyle | "true" | S3 호환 접근 방식 |
| checksumAlgorithm | "" | S3 API 호환성 설정 |
| existingSecret | cloud-credentials | 인증키가 저장된 Secret 이름 |
| deployNodeAgent | true | FSB 사용 시 필수 |
| uploaderType | kopia | 파일 백업 처리 도구 |
| snapshotsEnabled | false | 스토리지 스냅샷 비활성화 |
| podVolumePath | /var/lib/kubelet/pods | Node Agent가 접근할 kubelet 경로 |

이번 환경에서는 Public Endpoint 사용 시 403 오류가 발생했으며,
Private Endpoint로 변경한 후 정상적으로 연결되었다.

### 6.2. credentials-velero

NCP에서 발급받은 API 인증키를 입력한다.

```ini
[default]
aws_access_key_id=YOUR_ACCESS_KEY
aws_secret_access_key=YOUR_SECRET_KEY
```

AWS 형식의 인증 파일이지만 실제 값은 NCP API 인증키를 사용한다.

### 6.3. loki-pvc.yaml

| 설정 | 기준값 | 설명 |
|---|---|---|
| namespace | logging | Loki가 실행되는 Namespace |
| name | loki-pvc | Loki가 사용할 PVC 이름 |
| storageClassName | nks-block-storage | NCP CSI StorageClass |
| storage | 50Gi | 블록 스토리지 용량 |
| accessModes | ReadWriteOnce | 단일 노드 읽기·쓰기 |
| volumeMode | Filesystem | 파일시스템 방식 |

### 6.4. Loki Deployment

백업할 볼륨을 Annotation으로 지정한다.

```yaml
spec:
  template:
    metadata:
      annotations:
        backup.velero.io/backup-volumes: storage
```

여기서 storage는 PVC 이름이 아닌 Pod의 Volume 이름이다.

```yaml
volumes:
  - name: storage
    persistentVolumeClaim:
      claimName: loki-pvc
```

Annotation을 Deployment에 설정해야 Pod가 재생성되더라도 유지된다.

### 6.5. Backup / Schedule

| 설정 | 기준값 | 설명 |
|---|---|---|
| includedNamespaces | logging | 백업 대상 Namespace |
| storageLocation | default | 사용할 BackupStorageLocation 이름 |
| snapshotVolumes | false | 스냅샷 방식 비활성화 |
| defaultVolumesToFsBackup | false | Annotation이 지정된 볼륨만 파일 백업 |
| ttl | 720h0m0s | 백업 보관 기간 30일 |
| schedule | 0 * * * * | 매시간 정각 백업 |

현재 설정은 logging Namespace의 Kubernetes 리소스를 백업하며,
실제 볼륨 데이터는 Annotation이 지정된 볼륨만 백업한다.

## 7. NCP Block Storage CSI 설치

NCP 공공 콘솔에서 NKS Block Storage CSI Add-on을 설치한다.

### 설치 확인

```bash
kubectl get storageclass
kubectl get csidrivers
```

기준값:

- StorageClass: nks-block-storage
- CSI Driver: blk.csi.ncloud.com
- VolumeBindingMode: WaitForFirstConsumer

### PVC 생성

```bash
kubectl apply -f loki-pvc.yaml
```

PVC를 사용하는 Pod가 생성되면 CSI Driver가 Block Storage와 PV를
자동으로 생성한다.

기존 Loki Deployment가 해당 PVC를 사용하도록 설정한다.

```bash
kubectl get pods,pvc -n logging
kubectl get pv
```

Pod Running, PVC/PV Bound 상태를 확인한다.

> 기존 hostPath PVC를 교체하는 경우 기존 로그 데이터는 자동으로
> 이전되지 않는다. 데이터 보존이 필요하면 별도로 이전해야 한다.

## 8. Velero 설치

### 8.1. 인증키 Secret 생성

```bash
cp credentials-velero.example credentials-velero
chmod 600 credentials-velero
vi credentials-velero

kubectl create namespace velero

kubectl create secret generic cloud-credentials \
  -n velero \
  --from-file=cloud=./credentials-velero
```

### 8.2. Helm 설치

values.yaml의 버킷명 및 환경별 설정을 수정한 후 설치한다.

```bash
helm repo add vmware-tanzu \
  https://vmware-tanzu.github.io/helm-charts

helm repo update

helm upgrade --install velero vmware-tanzu/velero \
  -n velero \
  --version 12.2.5 \
  -f values.yaml
```

구축 기준 버전:

- Helm Chart: 12.2.5
- Velero: v1.18.2
- AWS Plugin: v1.14.3 예시

AWS Plugin의 실제 설치 버전 및 호환성은 설치 전 확인한다.

### 8.3. 설치 확인

```bash
kubectl get pods -n velero -o wide
kubectl get daemonset -n velero
kubectl get backupstoragelocations -n velero
```

정상 상태:

- Velero Server: Running
- Node Agent: Running
- BackupStorageLocation: Available

## 9. Loki 백업 대상 설정

```bash
kubectl patch deployment loki -n logging \
  --type=merge \
  --patch-file loki-deployment-patch.yaml
```

Loki Deployment가 존재하는 상태에서 실행한다.

Annotation 확인:

```bash
kubectl get deployment loki -n logging \
  -o jsonpath='{.spec.template.metadata.annotations.backup\.velero\.io/backup-volumes}{"\n"}'
```

정상 출력:

```text
storage
```

## 10. 수동 백업 및 확인

### 백업 실행

```bash
kubectl apply -f loki-backup.yaml
```

### 백업 상태 확인

```bash
kubectl get backups -n velero
kubectl get podvolumebackups -n velero -w
```

```bash
kubectl describe podvolumebackups -n velero
```

실제 PVC 데이터 백업 성공 기준:

- PodVolumeBackup 생성
- Phase: Completed
- Volume: storage
- Uploader Type: kopia
- Bytes Done / Total Bytes 확인
- Snapshot ID 생성

Backup 리소스만 Completed이고 PodVolumeBackup이 없다면
실제 PVC 데이터는 백업되지 않았을 수 있다.

재시험 시 Backup의 metadata.name을 변경해야 한다.

### Object Storage 저장 경로

```text
버킷명/
└── velero/
    ├── backups/
    └── kopia/
        └── logging/
```

- backups: Kubernetes 리소스, 백업 정보 및 Velero 작업 로그
- kopia: 실제 볼륨 파일 백업 데이터

Kopia 데이터는 원본 로그 파일 그대로 저장되는 것이 아니며,
Velero 복구 작업을 통해 복원한다.

## 11. 자동 백업 설정

```bash
kubectl apply -f loki-backup-schedule.yaml
```

```bash
kubectl get schedules -n velero
kubectl get backups -n velero
```

기본 백업 정책:

- 백업 주기: 매시간 정각
- 보관 기간: 30일
- 백업 방식: Kopia 기반 중복 제거 백업

## 12. 주요 장애 대응

| 증상 | 확인 사항 |
|---|---|
| Object Storage 403 | Private Endpoint, 인증키, 버킷 접근 권한 |
| BackupStorageLocation Unavailable | Endpoint, 인증 및 네트워크 통신 |
| PVC Pending | CSI 설치 여부, StorageClass, Pod 생성 여부 |
| PodVolumeBackup 미생성 | hostPath 여부, Annotation 및 Volume 이름 |
| PodVolumeBackup Failed | Node Agent, kubelet 경로, Kopia Repository |
| 백업 데이터 용량이 작음 | Loki 로그가 실제 디스크에 기록됐는지 확인 |

### 실제 Loki 데이터 확인

```bash
kubectl exec -n logging deployment/loki -- du -ah /loki
```

Loki가 메모리에 보관 중인 로그는 파일시스템 백업에 포함되지 않는다.
필요한 경우 WAL 및 Chunk Flush 설정을 확인한다.

## 13. 운영 시 주의사항

- StorageClass의 ReclaimPolicy가 Delete이면 PVC 삭제 시 실제
  Block Storage도 삭제될 수 있다.
- Object Storage의 수명주기 정책으로 Kopia 데이터를 임의 삭제하지 않는다.
- FSB는 실행 중인 파일을 읽으므로 데이터 일관성을 별도로 고려해야 한다.
- 백업 성공 여부뿐만 아니라 실제 복구 및 Loki 로그 조회까지 검증한다.
- 인증키는 GitHub에 업로드하지 않는다.

## 14. 구축 검증 결과

- NCP Block Storage CSI 동적 프로비저닝 성공
- NCP Object Storage Private Endpoint 연동 성공
- Velero File System Backup 성공
- PodVolumeBackup Completed 및 Kopia Snapshot ID 생성 확인
- 실제 파일 백업 용량: 253 Bytes

실제 대용량 로그 백업, 자동 백업 및 복구 테스트는 추가 검증이 필요하다.

## 참고 문서

- [Velero File System Backup](https://velero.io/docs/v1.18/file-system-backup/)
- [Velero AWS Plugin](https://github.com/vmware-tanzu/velero-plugin-for-aws)
- [NCP 공공 Block Storage CSI](https://guide-gov.ncloud-docs.com/docs/k8s-k8suse-bscsi)
