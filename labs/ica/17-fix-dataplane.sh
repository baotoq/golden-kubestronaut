DOMAIN=troubleshooting MINUTES=10
TITLE="Tìm lỗi 503 ở data plane"
DOC=https://istio.io/latest/docs/ops/common-problems/network-issues/
read -rd '' TASK <<'EOF'
In the namespace shop, the pod client calls http://pay.bank and http://httpbin.bank:8000. Both calls fail. The mesh requires strict mTLS.

1. Fix both calls. Strict mTLS must stay on, and you may not delete any PeerAuthentication.
2. Every pod in bank must be in the mesh.
3. Write the Envoy response flag that the client proxy logged for the failed calls to httpbin into /work/flag.txt (2 letters, look before you fix).
EOF
read -rd '' HINT <<'EOF'
Access log của proxy: `kubectl -n shop logs deploy/client -c istio-proxy`. Cờ nằm ngay sau mã HTTP.
So `istioctl proxy-status` với danh sách pod để tìm pod thiếu sidecar. Rồi xem DestinationRule trong bank.
EOF
read -rd '' WHY <<'EOF'
httpbin: DestinationRule có `tls.mode: DISABLE` nên bên gọi gửi chữ thường, còn bên nhận đòi mTLS. Bên nhận ngắt kết nối, sinh cờ UC (upstream connection termination).
pay: pod có nhãn `sidecar.istio.io/inject: "false"` nên không có sidecar, không nói được mTLS mà policy của mesh yêu cầu.
Chỉ đặt `tls.mode` khi thật cần. Bình thường Istio tự dùng mTLS.
EOF
setup() {
  need_istio; mesh_ns shop bank; client shop; bin bank; web bank pay v1; rm -f /work/flag.txt
  kubectl -n bank patch deploy pay-v1 -p '{"spec":{"template":{"metadata":{"labels":{"sidecar.istio.io/inject":"false"}}}}}'
  apply <<'Y'
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: default, namespace: istio-system}
spec: {mtls: {mode: STRICT}}
---
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata: {name: httpbin, namespace: bank}
spec: {host: httpbin.bank.svc.cluster.local, trafficPolicy: {tls: {mode: DISABLE}}}
---
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata: {name: pay, namespace: bank}
spec: {host: pay.bank.svc.cluster.local, trafficPolicy: {tls: {mode: ISTIO_MUTUAL}}}
Y
  kubectl -n bank rollout status deploy --timeout=120s; kubectl -n shop rollout status deploy --timeout=120s
}
solve() {
kubectl -n shop exec deploy/client -c curl -- curl -s http://httpbin.bank:8000/get || true
kubectl -n shop logs deploy/client -c istio-proxy --tail=5
echo UC > /work/flag.txt
istioctl proxy-status
kubectl -n bank patch destinationrule httpbin --type=merge -p '{"spec":{"trafficPolicy":{"tls":{"mode":"ISTIO_MUTUAL"}}}}'
kubectl -n bank patch deployment pay-v1 --type=json \
  -p '[{"op":"remove","path":"/spec/template/metadata/labels/sidecar.istio.io~1inject"}]'
kubectl -n bank rollout status deployment pay-v1
}
allside() { local n m; n=$(kubectl -n bank get pod --field-selector=status.phase=Running -o name | wc -l); m=$(jp '{range .items[*]}{.spec.initContainers[*].name} {.spec.containers[*].name}{"\n"}{end}' -n bank pod --field-selector=status.phase=Running | grep -c istio-proxy); [ "$n" = "$m" ]; }
check() {
  want "Gọi được pay.bank" has '^pay v1' from shop client http://pay.bank
  want "Gọi được httpbin.bank" is 200 fcode shop client http://httpbin.bank:8000/get
  want "Vẫn STRICT mTLS" is STRICT jp '{.spec.mtls.mode}' -n istio-system peerauthentication default
  want "Mọi pod trong bank có sidecar" allside
  want "Đúng cờ lỗi trong /work/flag.txt" is UC tr -d '[:space:]' </work/flag.txt
}
