DOMAIN=gitops MINUTES=11
TITLE="Canary tự kiểm tra bằng Argo Rollouts"
DOC=https://argo-rollouts.readthedocs.io/en/stable/features/analysis/
read -rd '' TASK <<'EOF'
Argo Rollouts is installed (kubectl argo rollouts). In the namespace shop the Deployment web (5 replicas, image hashicorp/http-echo:1.0.0) and its Service web run. The Service health-gate, port 80, answers at / with JSON: {"ok": true}

1. Replace the Deployment by the Rollout web with the same pod template and 5 replicas. Delete the Deployment.
2. Strategy canary: 20%, then the analysis, then 60%, then wait 10 seconds, then 100%.
3. AnalysisTemplate gate: call http://health-gate.shop.svc every 5 seconds, 3 times. The check is good when ok is true. One failure stops the rollout.
4. Roll out version 2: change the argument -text=v1 to -text=v2 and let it finish.
EOF
read -rd '' HINT <<'EOF'
Web provider: `provider.web.url`, `jsonPath: "{$.ok}"`, và `successCondition: result == true`. `failureLimit: 0` nghĩa là một lần hỏng là dừng.
Xem tiến trình: `kubectl argo rollouts get rollout web -n shop -w`.
EOF
read -rd '' WHY <<'EOF'
Deployment thường không biết app mới có lỗi nghiệp vụ hay không. Rollout đưa một phần nhỏ traffic qua bản mới, đo, rồi mới đi tiếp. Đo hỏng thì tự quay về bản cũ.
Không có service mesh thì tỷ lệ traffic được tính theo số pod: 20% của 5 pod là 1 pod.
EOF
setup() {
  only argo-rollouts; new_ns shop
  apply <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata: {name: web, namespace: shop}
spec:
  replicas: 5
  selector: {matchLabels: {app: web}}
  template:
    metadata: {labels: {app: web}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: web, image: hashicorp/http-echo:1.0.0, args: ["-text=v1", "-listen=:8080"], ports: [{containerPort: 8080}]}]
---
apiVersion: v1
kind: Service
metadata: {name: web, namespace: shop}
spec: {selector: {app: web}, ports: [{port: 80, targetPort: 8080}]}
---
apiVersion: v1
kind: ConfigMap
metadata: {name: gate, namespace: shop}
data: {default.conf: "server { listen 80; default_type application/json; return 200 '{\"ok\": true}'; }"}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: health-gate, namespace: shop}
spec:
  selector: {matchLabels: {app: health-gate}}
  template:
    metadata: {labels: {app: health-gate}}
    spec:
      containers: [{name: nginx, image: nginx:1.29-alpine, volumeMounts: [{name: c, mountPath: /etc/nginx/conf.d}]}]
      volumes: [{name: c, configMap: {name: gate}}]
---
apiVersion: v1
kind: Service
metadata: {name: health-gate, namespace: shop}
spec: {selector: {app: health-gate}, ports: [{port: 80}]}
Y
  kubectl -n shop rollout status deploy --timeout=120s
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: AnalysisTemplate
metadata: {name: gate, namespace: shop}
spec:
  metrics:
  - name: health
    interval: 5s
    count: 3
    failureLimit: 0
    successCondition: result == true
    provider:
      web:
        url: http://health-gate.shop.svc
        jsonPath: "{$.ok}"
---
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata: {name: web, namespace: shop}
spec:
  replicas: 5
  selector:
    matchLabels: {app: web}
  template:
    metadata:
      labels: {app: web}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: web
        image: hashicorp/http-echo:1.0.0
        args: ["-text=v1", "-listen=:8080"]
        ports: [{containerPort: 8080}]
  strategy:
    canary:
      steps:
      - setWeight: 20
      - analysis:
          templates:
          - templateName: gate
      - setWeight: 60
      - pause: {duration: 10s}
      - setWeight: 100
EOF
kubectl argo rollouts status web -n shop --timeout 2m
kubectl -n shop delete deployment web
kubectl -n shop patch rollout web --type=json \
  -p '[{"op":"replace","path":"/spec/template/spec/containers/0/args/0","value":"-text=v2"}]'
sleep 3
kubectl argo rollouts status web -n shop --timeout 3m
}
check() {
  want "Rollout web có 5 bản sẵn sàng" is 5 jp '{.status.readyReplicas}' -n shop rollout web
  want "Đã xóa Deployment web" fails kubectl -n shop get deploy web
  want "Các bước: 20, phân tích, 60, chờ, 100" has '20.*analysis.*gate.*60.*pause.*10' jp '{.spec.strategy.canary.steps}' -n shop rollout web
  want "AnalysisTemplate gate đúng số lần và khoảng cách" is "5s 3" jp '{.spec.metrics[0].interval} {.spec.metrics[0].count}' -n shop analysistemplate gate
  want "Phân tích đã chạy và thành công" has Successful jp '{.items[*].status.phase}' -n shop analysisrun
  want "v2 đã triển khai xong" is "Healthy -text=v2" jp '{.status.phase} {.spec.template.spec.containers[0].args[0]}' -n shop rollout web
}
