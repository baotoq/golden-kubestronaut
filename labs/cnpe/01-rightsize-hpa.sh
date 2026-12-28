DOMAIN=architecture MINUTES=8
TITLE="Chỉnh đúng cỡ và tự co giãn"
DOC=https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale-walkthrough/
read -rd '' TASK <<'EOF'
In the namespace shop, the Deployment api requests 1500m CPU and 1Gi memory per pod, but it uses much less. This costs money and blocks other pods.

1. Look at the real use (kubectl top). Write the memory use of one api pod in Mi (only the number, rounded) into /work/mem.txt
2. Set the requests of api to 100m CPU and 64Mi memory, and the memory limit to 128Mi. Do not set a CPU limit.
3. Create the HorizontalPodAutoscaler api: 2 to 6 replicas, target 60% CPU, and scale down by at most 1 pod per minute.
4. The Deployment batch in the same namespace must be able to run now. (It could not be scheduled before.)
EOF
read -rd '' HINT <<'EOF'
Tốc độ co lại nằm ở `behavior.scaleDown.policies` (type Pods, value 1, periodSeconds 60) của HPA autoscaling/v2.
EOF
read -rd '' WHY <<'EOF'
Scheduler giữ chỗ theo requests, không theo mức dùng thật. Requests thừa là tiền thừa, và làm pod khác Pending.
HPA tính phần trăm trên requests, nên thiếu requests CPU thì HPA không chạy được. Không đặt limit CPU để tránh bị bóp khi máy còn rảnh.
EOF
setup() {
  only; new_ns shop
  local cpu; cpu=$(kubectl get node cnpe-worker -o jsonpath='{.status.allocatable.cpu}')
  apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: api, namespace: shop}
spec:
  replicas: 2
  selector: {matchLabels: {app: api}}
  template:
    metadata: {labels: {app: api}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: api, image: mccutchen/go-httpbin:2.26.0, resources: {requests: {cpu: 1500m, memory: 1Gi}}}]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: batch, namespace: shop}
spec:
  selector: {matchLabels: {app: batch}}
  template:
    metadata: {labels: {app: batch}}
    spec:
      affinity: {podAffinity: {requiredDuringSchedulingIgnoredDuringExecution: [{topologyKey: kubernetes.io/hostname, labelSelector: {matchLabels: {app: api}}}]}}
      containers: [{name: batch, image: registry.k8s.io/pause:3.10, resources: {requests: {cpu: "$((cpu - 1))"}}}]
Y
  kubectl -n shop rollout status deploy/api --timeout=90s; rm -f /work/mem.txt
}
solve() {
until kubectl -n shop top pod -l app=api; do sleep 5; done
kubectl -n shop top pod -l app=api --no-headers | head -1 | awk '{print $3}' | tr -dc 0-9 > /work/mem.txt
kubectl -n shop set resources deployment api --requests=cpu=100m,memory=64Mi --limits=memory=128Mi
kubectl -n shop rollout status deployment api
kubectl apply -f - <<'EOF'
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: api
  namespace: shop
spec:
  scaleTargetRef: {apiVersion: apps/v1, kind: Deployment, name: api}
  minReplicas: 2
  maxReplicas: 6
  metrics:
  - type: Resource
    resource:
      name: cpu
      target: {type: Utilization, averageUtilization: 60}
  behavior:
    scaleDown:
      policies:
      - {type: Pods, value: 1, periodSeconds: 60}
EOF
}
R='.spec.template.spec.containers[0].resources'
check() {
  want "Có số đo bộ nhớ hợp lý" sh -c 'n=$(cat /work/mem.txt); [ "$n" -ge 1 ] && [ "$n" -le 60 ]'
  want "Requests đúng" is "100m 64Mi" jp "{$R.requests.cpu} {$R.requests.memory}" -n shop deploy api
  want "Limit bộ nhớ 128Mi, không có limit CPU" is "128Mi " jp "{$R.limits.memory} {$R.limits.cpu}" -n shop deploy api
  want "HPA 2 tới 6, 60% CPU" is "2 6 60" jp '{.spec.minReplicas} {.spec.maxReplicas} {.spec.metrics[0].resource.target.averageUtilization}' -n shop hpa api
  want "Co lại tối đa 1 pod mỗi phút" is "Pods 1 60" jp '{.spec.behavior.scaleDown.policies[0].type} {.spec.behavior.scaleDown.policies[0].value} {.spec.behavior.scaleDown.policies[0].periodSeconds}' -n shop hpa api
  WAIT=60 want "HPA đọc được số liệu" is True jp '{.status.conditions[?(@.type=="ScalingActive")].status}' -n shop hpa api
  WAIT=60 want "batch đã chạy được" is 1 jp '{.status.readyReplicas}' -n shop deploy batch
}
