DOMAIN=security MINUTES=10
TITLE="AuthorizationPolicy: chặn hết rồi mở từng phần"
DOC=https://istio.io/latest/docs/tasks/security/authorization/authz-http/
read -rd '' TASK <<'EOF'
All workloads use strict mTLS. In the namespace pay runs httpbin (port 8000). The callers are web (namespace shop, service account web) and batch (namespace shop, service account batch).

1. Deny all requests to all workloads in pay by default. Name the policy deny-all.
2. Allow the service account web to send GET requests to /get and to paths that begin with /status/. Name it allow-web.
3. Allow the service account batch to send POST requests to /post. Name it allow-batch.
4. The path /status/500 must be blocked for everybody. Name it block-500.
EOF
read -rd '' HINT <<'EOF'
Chặn hết: `spec: {}`. Người gọi được nhận ra bằng `principals`, dạng `cluster.local/ns/<ns>/sa/<sa>`.
Mục 4 dùng `action: DENY`.
EOF
read -rd '' WHY <<'EOF'
Thứ tự xét là CUSTOM, DENY, rồi ALLOW. Vì vậy block-500 thắng dù allow-web cho phép /status/*.
`spec: {}` là ALLOW mà không có luật nào, nên không ai khớp, tức là chặn hết. `principals` chỉ có khi traffic dùng mTLS.
EOF
setup() {
  need_istio; mesh_ns shop pay; bin pay; client shop web; client shop batch
  apply <<Y
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata: {name: default, namespace: istio-system}
spec: {mtls: {mode: STRICT}}
Y
  ready shop; ready pay
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: deny-all
  namespace: pay
spec: {}
---
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: allow-web
  namespace: pay
spec:
  selector:
    matchLabels: {app: httpbin}
  action: ALLOW
  rules:
  - from:
    - source:
        principals: ["cluster.local/ns/shop/sa/web"]
    to:
    - operation:
        methods: ["GET"]
        paths: ["/get", "/status/*"]
---
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: allow-batch
  namespace: pay
spec:
  selector:
    matchLabels: {app: httpbin}
  action: ALLOW
  rules:
  - from:
    - source:
        principals: ["cluster.local/ns/shop/sa/batch"]
    to:
    - operation:
        methods: ["POST"]
        paths: ["/post"]
---
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: block-500
  namespace: pay
spec:
  action: DENY
  rules:
  - to:
    - operation:
        paths: ["/status/500"]
EOF
}
B=http://httpbin.pay:8000
check() {
  want "Có policy deny-all" kubectl -n pay get authorizationpolicies.security.istio.io deny-all
  want "web: GET /get được" is 200 fcode shop web $B/get
  want "web: GET /status/204 được" is 204 fcode shop web $B/status/204
  want "web: GET /headers bị chặn" is 403 fcode shop web $B/headers
  want "web: POST /post bị chặn" is 403 fcode shop web -X POST $B/post
  want "batch: POST /post được" is 200 fcode shop batch -X POST $B/post
  want "batch: GET /get bị chặn" is 403 fcode shop batch $B/get
  want "/status/500 bị chặn với mọi người" is 403 fcode shop web $B/status/500
}
