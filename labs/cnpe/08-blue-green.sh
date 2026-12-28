DOMAIN=gitops MINUTES=9
TITLE="Blue/green: xem trước rồi mới chuyển"
DOC=https://argo-rollouts.readthedocs.io/en/stable/features/bluegreen/
read -rd '' TASK <<'EOF'
In the namespace pay the Rollout pay (2 replicas, text v1) uses the strategy canary. Change it to blue/green:

1. The Service pay-live gets the live traffic; the Service pay-preview shows the new version. Create both (port 80 to 8080).
2. A new version goes live only after somebody promotes it. The old pods stay for 5 minutes after the switch.
3. Roll out v2 (argument -text=v2) and promote it.
4. Roll out v3 (argument -text=v3), but do not promote it: at the end pay-live answers v2 and pay-preview answers v3.
EOF
read -rd '' HINT <<'EOF'
`strategy.blueGreen`: `activeService`, `previewService`, `autoPromotionEnabled: false`, `scaleDownDelaySeconds: 300`. Duyệt: `kubectl argo rollouts promote pay -n pay`.
EOF
read -rd '' WHY <<'EOF'
Blue/green chuyển 100% traffic một lần, và quay lại cũng tức thì vì pod cũ còn sống. Đổi lại phải trả gấp đôi tài nguyên lúc chuyển.
Argo Rollouts tự thêm nhãn băm vào selector của hai Service để trỏ đúng bộ pod.
EOF
setup() {
  only argo-rollouts; new_ns pay
  apply <<'Y'
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata: {name: pay, namespace: pay}
spec:
  replicas: 2
  selector: {matchLabels: {app: pay}}
  template:
    metadata: {labels: {app: pay}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: pay, image: hashicorp/http-echo:1.0.0, args: ["-text=v1", "-listen=:8080"], ports: [{containerPort: 8080}]}]
  strategy: {canary: {}}
---
apiVersion: v1
kind: Pod
metadata: {name: client, namespace: pay}
spec: {containers: [{name: curl, image: curlimages/curl:8.24.0, command: [sleep, infinity]}]}
Y
  kubectl argo rollouts status pay -n pay --timeout 90s; kubectl -n pay wait --for=condition=Ready pod/client --timeout=60s
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Service
metadata: {name: pay-live, namespace: pay}
spec:
  selector: {app: pay}
  ports: [{port: 80, targetPort: 8080}]
---
apiVersion: v1
kind: Service
metadata: {name: pay-preview, namespace: pay}
spec:
  selector: {app: pay}
  ports: [{port: 80, targetPort: 8080}]
EOF
kubectl -n pay patch rollout pay --type=json -p '[{"op":"replace","path":"/spec/strategy","value":{"blueGreen":{
  "activeService":"pay-live","previewService":"pay-preview","autoPromotionEnabled":false,"scaleDownDelaySeconds":300}}}]'
sleep 5
kubectl -n pay patch rollout pay --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/args/0","value":"-text=v2"}]'
kubectl -n pay wait rollout/pay --for=jsonpath='{.status.phase}'=Paused --timeout=90s
kubectl argo rollouts promote pay -n pay
kubectl argo rollouts status pay -n pay --timeout 90s
kubectl -n pay patch rollout pay --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/args/0","value":"-text=v3"}]'
kubectl -n pay wait rollout/pay --for=jsonpath='{.status.phase}'=Paused --timeout=90s
}
c() { kubectl -n pay exec client -- curl -s -m 3 "http://$1"; }
check() {
  want "Đang dùng blue/green với 2 Service" is "pay-live pay-preview" jp '{.spec.strategy.blueGreen.activeService} {.spec.strategy.blueGreen.previewService}' -n pay rollout pay
  want "Phải có người duyệt" is false jp '{.spec.strategy.blueGreen.autoPromotionEnabled}' -n pay rollout pay
  want "Giữ pod cũ 5 phút" is 300 jp '{.spec.strategy.blueGreen.scaleDownDelaySeconds}' -n pay rollout pay
  want "pay-live trả v2" has '^v2' c pay-live
  want "pay-preview trả v3" has '^v3' c pay-preview
}
