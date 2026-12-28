DOMAIN=security MINUTES=9
TITLE="Xác thực và phân quyền giữa các pod bằng mTLS"
DOC=https://istio.io/latest/docs/concepts/security/
read -rd '' TASK <<'EOF'
Istio runs in this cluster. The namespaces shop and pay are in the mesh; the namespace old is not.

1. Pods in pay must accept only mutual TLS. Name the PeerAuthentication default.
2. The app ledger (namespace pay, port 80) may be called only by the service account checkout of the namespace shop, only with GET. Name the AuthorizationPolicy ledger.
3. The SPIFFE identity of the pod checkout: write it to /work/spiffe.txt (form spiffe://...).
EOF
read -rd '' HINT <<'EOF'
Danh tính lấy từ service account: `istioctl proxy-config secret deploy/checkout -n shop -o json`, giải mã chứng chỉ rồi đọc SAN bằng openssl.
Trong AuthorizationPolicy, `principals` không có phần `spiffe://`.
EOF
read -rd '' WHY <<'EOF'
IP của pod thay đổi liên tục nên không dùng làm danh tính được. mTLS cấp cho mỗi service account một chứng chỉ có tên dạng SPIFFE.
NetworkPolicy chặn ở L3/L4 theo nhãn. AuthorizationPolicy chặn theo danh tính đã xác thực và theo method, path. Nên dùng cả hai.
EOF
setup() {
  reset_all; need_istio; new_ns shop pay old; kubectl label ns shop pay istio-injection=enabled
  bin pay ledger; client shop checkout; client shop cron; client old checkout; ready pay; ready shop; ready old; rm -f /work/spiffe.txt
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: default, namespace: pay}
spec:
  mtls: {mode: STRICT}
---
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata: {name: ledger, namespace: pay}
spec:
  selector:
    matchLabels: {app: ledger}
  action: ALLOW
  rules:
  - from:
    - source:
        principals: ["cluster.local/ns/shop/sa/checkout"]
    to:
    - operation: {methods: ["GET"]}
EOF
istioctl proxy-config secret deploy/checkout -n shop -o json \
  | jq -r '.dynamicActiveSecrets[] | select(.name=="default") | .secret.tlsCertificate.certificateChain.inlineBytes' \
  | base64 -d | openssl x509 -noout -ext subjectAltName | grep -o 'spiffe://.*' > /work/spiffe.txt
}
check() {
  want "pay chỉ nhận mTLS" is STRICT jp '{.spec.mtls.mode}' -n pay peerauthentication default
  want "checkout GET được" is 200 fcode shop checkout http://ledger.pay/get
  want "checkout POST bị 403" is 403 fcode shop checkout -X POST http://ledger.pay/post
  want "cron bị 403" is 403 fcode shop cron http://ledger.pay/get
  want "Pod ngoài mesh bị ngắt" is 000 fcode old checkout http://ledger.pay/get
  want "Đúng danh tính SPIFFE" is spiffe://cluster.local/ns/shop/sa/checkout cat /work/spiffe.txt
}
