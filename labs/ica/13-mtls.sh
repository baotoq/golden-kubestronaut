DOMAIN=security MINUTES=7
TITLE="Bật mTLS STRICT, chừa một cổng"
DOC=https://istio.io/latest/docs/tasks/security/authentication/authn-policy/
read -rd '' TASK <<'EOF'
The namespaces shop and pay are in the mesh. The namespace legacy is not (no sidecars).

1. Require mTLS for all workloads of the whole mesh.
2. Exception: the workload httpbin in the namespace pay must still accept plain text on its container port 8080, because legacy calls it. Name this policy httpbin.
3. No other workload may accept plain text.
EOF
read -rd '' HINT <<'EOF'
PeerAuthentication cho cả mesh: đặt trong istio-system, tên `default`, không có selector.
Ngoại lệ theo cổng: `portLevelMtls`, và policy này bắt buộc có `selector`.
EOF
read -rd '' WHY <<'EOF'
Policy hẹp hơn thắng: cổng, rồi workload, rồi namespace, rồi mesh.
`portLevelMtls` dùng cổng của container (8080), không phải cổng của Service (8000).
EOF
setup() { need_istio; mesh_ns shop pay; plain_ns legacy; web shop cart v1; bin pay; client shop; client legacy; ready shop; ready pay; ready legacy; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: default
  namespace: istio-system
spec:
  mtls: {mode: STRICT}
---
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: httpbin
  namespace: pay
spec:
  selector:
    matchLabels: {app: httpbin}
  mtls: {mode: STRICT}
  portLevelMtls:
    8080: {mode: PERMISSIVE}
EOF
}
check() {
  want "Cả mesh là STRICT" is STRICT jp '{.spec.mtls.mode}' -n istio-system peerauthentication default
  want "Ngoại lệ cho cổng 8080" is PERMISSIVE jp '{.spec.portLevelMtls.8080.mode}' -n pay peerauthentication httpbin
  want "legacy không gọi được cart" is 000 fcode legacy client http://cart.shop
  want "legacy vẫn gọi được httpbin" is 200 fcode legacy client http://httpbin.pay:8000/get
  want "Trong mesh gọi cart bình thường" is 200 fcode shop client http://cart.shop
}
