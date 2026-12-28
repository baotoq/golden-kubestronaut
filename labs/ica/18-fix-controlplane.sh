DOMAIN=troubleshooting MINUTES=9
TITLE="Sửa control plane"
DOC=https://istio.io/latest/docs/ops/diagnostic-tools/proxy-cmd/
read -rd '' TASK <<'EOF'
Two things are wrong in this cluster:

1. New pods in the namespace shop cannot be created. Deployment cart-v2 has no pods.
2. The VirtualService cart in shop sends all traffic to v2, but the proxies do not know about it.

Find the cause, repair the control plane, and make sure that:
- cart-v2 runs with a sidecar
- the pod client gets "cart v2" from http://cart
- the listeners, clusters, endpoints and routes of the client proxy are in sync

Save the output of istioctl proxy-config routes for the client pod in /work/routes.txt.
EOF
read -rd '' HINT <<'EOF'
`kubectl -n shop get events` cho biết vì sao không tạo được pod. Rồi xem istiod: `kubectl -n istio-system get deploy,pod,endpointslices`.
EOF
read -rd '' WHY <<'EOF'
istiod bị scale về 0. Webhook gắn sidecar không ai trả lời nên API server từ chối tạo pod.
Proxy cũ vẫn chạy bằng cấu hình cuối cùng nó nhận được, nên app không chết ngay, chỉ không nhận thay đổi mới. Đây là điểm đề hay hỏi.
EOF
setup() {
  need_istio; mesh_ns shop; web shop cart v1; client shop; ready shop; rm -f /work/routes.txt
  kubectl -n istio-system scale deploy istiod --replicas=0
  kubectl -n istio-system wait --for=delete pod -l app=istiod --timeout=60s
  # tắt tạm webhook kiểm tra để tạo được cấu hình khi istiod đã tắt
  kubectl get validatingwebhookconfiguration -o name | grep istio | xargs -r -I{} kubectl patch {} --type=json -p '[{"op":"replace","path":"/webhooks/0/failurePolicy","value":"Ignore"}]'
  web shop cart v2
  apply <<'Y'
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata: {name: cart, namespace: shop}
spec: {host: cart, subsets: [{name: v2, labels: {version: v2}}]}
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata: {name: cart, namespace: shop}
spec: {hosts: [cart], http: [{route: [{destination: {host: cart, subset: v2}}]}]}
Y
}
solve() {
kubectl -n shop get events --sort-by=.lastTimestamp | tail -5
kubectl -n istio-system get deployment istiod
kubectl -n istio-system scale deployment istiod --replicas=1
kubectl -n istio-system rollout status deployment istiod
kubectl -n shop rollout restart deployment cart-v2
kubectl -n shop rollout status deployment cart-v2
istioctl proxy-status
istioctl proxy-config routes deploy/client -n shop > /work/routes.txt
}
check() {
  want "istiod đang chạy" is 1 jp '{.status.readyReplicas}' -n istio-system deploy istiod
  want "cart-v2 có pod kèm sidecar" has istio-proxy jp '{.items[*].spec.initContainers[*].name} {.items[*].spec.containers[*].name}' -n shop pod -l version=v2 --field-selector=status.phase=Running
  want "client nhận cart v2" has '^cart v2' from shop client http://cart
  want "Proxy của client đã nối vào istiod" has 'client.*istiod' istioctl proxy-status
  want "/work/routes.txt có route của cart" has 'cart' cat /work/routes.txt
}
