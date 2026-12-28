DOMAIN=architecture MINUTES=8
TITLE="Lưu trữ và trải pod ra nhiều zone"
DOC=https://kubernetes.io/docs/concepts/scheduling-eviction/topology-spread-constraints/
read -rd '' TASK <<'EOF'
The cluster has two nodes in the zones zone-a and zone-b. In the namespace data:

1. Create the StorageClass keep: provisioner rancher.io/local-path, the volume is created only when a pod uses it, and the data stays when the claim is deleted.
2. Create the StatefulSet db: 2 replicas, image registry.k8s.io/pause:3.10, headless Service db, a volume claim template data (100Mi, StorageClass keep) mounted at /data.
3. The pods of db must be spread over the zones: the difference may be at most 1, and a pod that would break this rule must wait.
4. Create a PodDisruptionBudget db: at least 1 pod stays available during a node drain.
EOF
read -rd '' HINT <<'EOF'
StorageClass: `volumeBindingMode: WaitForFirstConsumer`, `reclaimPolicy: Retain`. Spread: `maxSkew: 1`, `whenUnsatisfiable: DoNotSchedule`.
EOF
read -rd '' WHY <<'EOF'
Tạo volume ngay (Immediate) có thể đặt volume ở zone mà pod không chạy được. WaitForFirstConsumer đợi scheduler chọn node rồi mới tạo.
PDB chỉ bảo vệ khi drain hay nâng cấp, không cứu được lúc node chết. Trải pod theo zone mới lo việc đó.
EOF
setup() { only; new_ns data; kubectl delete sc keep --ignore-not-found; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata: {name: keep}
provisioner: rancher.io/local-path
volumeBindingMode: WaitForFirstConsumer
reclaimPolicy: Retain
---
apiVersion: v1
kind: Service
metadata: {name: db, namespace: data}
spec:
  clusterIP: None
  selector: {app: db}
  ports: [{port: 5432}]
---
apiVersion: apps/v1
kind: StatefulSet
metadata: {name: db, namespace: data}
spec:
  serviceName: db
  replicas: 2
  selector:
    matchLabels: {app: db}
  template:
    metadata:
      labels: {app: db}
    spec:
      topologySpreadConstraints:
      - maxSkew: 1
        topologyKey: topology.kubernetes.io/zone
        whenUnsatisfiable: DoNotSchedule
        labelSelector:
          matchLabels: {app: db}
      containers:
      - name: db
        image: registry.k8s.io/pause:3.10
        volumeMounts:
        - {name: data, mountPath: /data}
  volumeClaimTemplates:
  - metadata: {name: data}
    spec:
      accessModes: [ReadWriteOnce]
      storageClassName: keep
      resources: {requests: {storage: 100Mi}}
---
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata: {name: db, namespace: data}
spec:
  minAvailable: 1
  selector:
    matchLabels: {app: db}
EOF
kubectl -n data rollout status statefulset db --timeout=2m
}
check() {
  want "StorageClass đúng" is "WaitForFirstConsumer Retain" jp '{.volumeBindingMode} {.reclaimPolicy}' sc keep
  WAIT=60 want "2 pod db đang chạy" is 2 jp '{.status.readyReplicas}' -n data sts db
  want "2 volume đã gắn, dùng class keep" is "Bound Bound" jp '{.items[?(@.spec.storageClassName=="keep")].status.phase}' -n data pvc
  want "Mỗi zone một pod" has '^2$' sh -c 'kubectl -n data get pod -l app=db -o jsonpath="{.items[*].spec.nodeName}" | tr " " "\n" | sort -u | grep -c .'
  want "Luật trải theo zone là bắt buộc" is "1 topology.kubernetes.io/zone DoNotSchedule" jp '{.spec.template.spec.topologySpreadConstraints[0].maxSkew} {.spec.template.spec.topologySpreadConstraints[0].topologyKey} {.spec.template.spec.topologySpreadConstraints[0].whenUnsatisfiable}' -n data sts db
  want "PDB cho phép mất 1 pod" is 1 jp '{.status.disruptionsAllowed}' -n data pdb db
}
