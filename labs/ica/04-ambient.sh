DOMAIN=install MINUTES=10
TITLE="Ambient mode và waypoint"
DOC=https://istio.io/latest/docs/ambient/getting-started/
read -rd '' TASK <<'EOF'
Istio is not installed.

1. Install Istio with the ambient profile.
2. Add the namespace shop to the ambient mesh. The pods must not restart and must not get a sidecar.
3. Create a waypoint named waypoint in shop and make the namespace use it.
4. Create an AuthorizationPolicy named cart-get in shop, bound to the Service cart, that allows only GET requests.
EOF
read -rd '' HINT <<'EOF'
Nhãn của ambient là `istio.io/dataplane-mode`. Waypoint: `istioctl waypoint apply --help`, chú ý `--enroll-namespace`.
Policy L7 gắn vào Service bằng `targetRefs`, không dùng `selector`.
EOF
read -rd '' WHY <<'EOF'
ztunnel chạy trên mỗi node, chỉ lo mTLS và L4. Muốn xét method, path hay header (L7) thì phải có waypoint.
Policy L7 dùng `selector` sẽ do ztunnel xử lý, mà ztunnel không hiểu L7, nên phải gắn vào Service bằng `targetRefs`.
EOF
setup() { no_istio; plain_ns shop; web shop cart v1; client shop; ready shop; jp '{.items[*].metadata.uid}' -n shop pod >/work/.state/uids; }
solve() {
istioctl install -y --set profile=ambient
kubectl label namespace shop istio.io/dataplane-mode=ambient
istioctl waypoint apply -n shop --enroll-namespace --wait
kubectl apply -f - <<'EOF'
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: cart-get
  namespace: shop
spec:
  targetRefs:
  - kind: Service
    group: ""
    name: cart
  action: ALLOW
  rules:
  - to:
    - operation:
        methods: ["GET"]
EOF
}
check() {
  want "ztunnel đang chạy" kubectl -n istio-system rollout status ds/ztunnel --timeout=3s
  want "shop ở ambient mode" is ambient jp '{.metadata.labels.istio\.io/dataplane-mode}' ns shop
  want "Pod không có sidecar" hasnt istio-proxy jp '{.items[*].spec.initContainers[*].name} {.items[*].spec.containers[*].name}' -n shop pod -l app
  want "Pod cũ không bị tạo lại" has "$(cut -d' ' -f1 /work/.state/uids)" jp '{.items[*].metadata.uid}' -n shop pod
  want "Waypoint sẵn sàng" is True jp '{.status.conditions[?(@.type=="Programmed")].status}' -n shop gtw waypoint
  want "Namespace dùng waypoint" is waypoint jp '{.metadata.labels.istio\.io/use-waypoint}' ns shop
  want "GET được phép" is 200 fcode shop client http://cart
  want "POST bị chặn (403)" is 403 fcode shop client -X POST http://cart
}
