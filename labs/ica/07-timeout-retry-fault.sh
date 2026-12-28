DOMAIN=traffic MINUTES=8
TITLE="Timeout, retry và bơm lỗi"
DOC=https://istio.io/latest/docs/tasks/traffic-management/fault-injection/
read -rd '' TASK <<'EOF'
In the namespace shop, the pod client calls http://httpbin:8000.
Create one VirtualService named httpbin with these rules, in this order:

1. Requests with the header x-chaos: abort get HTTP 418, all of them, without reaching the app.
2. Requests with the header x-chaos: slow are delayed by 3 seconds, all of them.
3. All other requests: total timeout 2 seconds, and up to 3 retries of 500 ms each, on 5xx and connect-failure.
EOF
read -rd '' HINT <<'EOF'
`fault.abort` dùng `httpStatus`, `fault.delay` dùng `fixedDelay`. Cả hai có `percentage.value`.
Retry nằm ở `retries`: attempts, perTryTimeout, retryOn.
EOF
read -rd '' WHY <<'EOF'
`timeout` là tổng thời gian, gồm cả các lần retry. `perTryTimeout` là cho mỗi lần thử.
Fault được bơm ở sidecar của bên gọi, nên bên gọi phải có sidecar. Trong một route có fault thì timeout và retry không có tác dụng, nên đề tách thành route riêng.
EOF
setup() { need_istio; mesh_ns shop; bin shop; client shop; ready shop; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: httpbin
  namespace: shop
spec:
  hosts: ["httpbin"]
  http:
  - match:
    - headers:
        x-chaos: {exact: abort}
    fault:
      abort:
        httpStatus: 418
        percentage: {value: 100}
    route:
    - destination: {host: httpbin}
  - match:
    - headers:
        x-chaos: {exact: slow}
    fault:
      delay:
        fixedDelay: 3s
        percentage: {value: 100}
    route:
    - destination: {host: httpbin}
  - route:
    - destination: {host: httpbin}
    timeout: 2s
    retries:
      attempts: 3
      perTryTimeout: 500ms
      retryOn: 5xx,connect-failure
EOF
}
slow() { local t; t=$(from shop client -o /dev/null -w '%{time_total}' -H 'x-chaos: slow' http://httpbin:8000/get); awk "BEGIN{exit !($t>=3 && $t<4.5)}"; }
check() {
  want "x-chaos: abort nhận 418" is 418 fcode shop client -H 'x-chaos: abort' http://httpbin:8000/get
  want "x-chaos: slow trễ 3 giây" slow
  want "Request thường vẫn 200" is 200 fcode shop client http://httpbin:8000/get
  want "Quá thời gian thì bị 504" is 504 fcode shop client http://httpbin:8000/delay/5
  want "Timeout 2s" has '(^| )2s( |$)' jp '{.spec.http[*].timeout}' -n shop vs httpbin
  want "Retry 3 lần, mỗi lần 500ms" is "3 500ms" jp '{.spec.http[*].retries.attempts} {.spec.http[*].retries.perTryTimeout}' -n shop vs httpbin
  want "Retry khi 5xx và connect-failure" has '5xx.*connect-failure|connect-failure.*5xx' jp '{.spec.http[*].retries.retryOn}' -n shop vs httpbin
}
