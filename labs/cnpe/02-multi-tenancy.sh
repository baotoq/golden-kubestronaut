DOMAIN=architecture MINUTES=9
TITLE="Chia cụm cho nhiều team"
DOC=https://kubernetes.io/docs/concepts/security/multi-tenancy/
read -rd '' TASK <<'EOF'
Prepare the namespace team-red for a team. The namespace team-blue belongs to another team.

1. ResourceQuota team: requests.cpu 2, requests.memory 2Gi, limits.memory 4Gi, at most 10 pods, no Services of type LoadBalancer.
2. LimitRange defaults: a container without values gets the request 100m CPU / 128Mi and the limit 256Mi memory. No container may ask for more than 1Gi memory.
3. NetworkPolicy isolate: pods in team-red accept traffic only from pods in team-red.
4. The namespace enforces the Pod Security Standard restricted.
5. PriorityClass team-high: value 100000, must never preempt other pods.
EOF
read -rd '' HINT <<'EOF'
Cấm LoadBalancer bằng quota: `services.loadbalancers: "0"`. Pod Security là nhãn `pod-security.kubernetes.io/enforce`. PriorityClass: `preemptionPolicy: Never`.
EOF
read -rd '' WHY <<'EOF'
Có quota cho CPU hay bộ nhớ thì mọi pod phải khai requests/limits, nếu không sẽ bị từ chối. LimitRange điền giúp giá trị mặc định nên hai thứ luôn đi cùng nhau.
Namespace chỉ tách tên. Muốn tách thật cần thêm quota (tài nguyên), NetworkPolicy (mạng), RBAC (quyền), Pod Security (đặc quyền).
EOF
setup() { only; new_ns team-red team-blue; kubectl delete priorityclass team-high --ignore-not-found; }
solve() {
kubectl label namespace team-red pod-security.kubernetes.io/enforce=restricted
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: ResourceQuota
metadata: {name: team, namespace: team-red}
spec:
  hard:
    requests.cpu: "2"
    requests.memory: 2Gi
    limits.memory: 4Gi
    pods: "10"
    services.loadbalancers: "0"
---
apiVersion: v1
kind: LimitRange
metadata: {name: defaults, namespace: team-red}
spec:
  limits:
  - type: Container
    defaultRequest: {cpu: 100m, memory: 128Mi}
    default: {memory: 256Mi}
    max: {memory: 1Gi}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: isolate, namespace: team-red}
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector: {}
---
apiVersion: scheduling.k8s.io/v1
kind: PriorityClass
metadata: {name: team-high}
value: 100000
preemptionPolicy: Never
EOF
}
pod() { # pod <tên> <thêm vào container> [thêm vào spec]
  kubectl -n team-red delete pod "$1" --ignore-not-found --now >/dev/null 2>&1
  apply <<Y
apiVersion: v1
kind: Pod
metadata: {name: $1, namespace: team-red}
spec:
  securityContext: {runAsNonRoot: true, runAsUser: 1000, seccompProfile: {type: RuntimeDefault}}
  containers: [{name: c, image: registry.k8s.io/pause:3.10, securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}$2}]
Y
}
lbtest() { kubectl -n team-red create svc loadbalancer lbtest --tcp=80 --dry-run=server; }
check() {
  want "Quota đủ 5 mục" is "2 2Gi 4Gi 10 0" jp '{.spec.hard.requests\.cpu} {.spec.hard.requests\.memory} {.spec.hard.limits\.memory} {.spec.hard.pods} {.spec.hard.services\.loadbalancers}' -n team-red quota team
  WAIT=5 want "Tạo Service LoadBalancer bị từ chối" has 'exceeded quota|forbidden' lbtest
  WAIT=30 want "Pod không khai gì vẫn tạo được" pod check-ok ''
  want "Pod đó nhận giá trị mặc định" is "100m 128Mi 256Mi" jp '{.spec.containers[0].resources.requests.cpu} {.spec.containers[0].resources.requests.memory} {.spec.containers[0].resources.limits.memory}' -n team-red pod check-ok
  WAIT=1 want "Xin 2Gi bộ nhớ bị từ chối" has 'maximum memory' pod check-big ', resources: {limits: {memory: 2Gi}}'
  WAIT=1 want "Pod chạy bằng quyền root bị từ chối" has 'violates PodSecurity' kubectl -n team-red run check-root --image=registry.k8s.io/pause:3.10 --privileged --dry-run=server
  want "Chỉ nhận traffic trong namespace" is '[{"from":[{"podSelector":{}}]}]' jp '{.spec.ingress}' -n team-red netpol isolate
  want "PriorityClass không giành chỗ" is "100000 Never" jp '{.value} {.preemptionPolicy}' priorityclass team-high
  kubectl -n team-red delete pod check-ok check-big --now --ignore-not-found >/dev/null 2>&1
}
