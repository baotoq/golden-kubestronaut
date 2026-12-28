DOMAIN=traffic MINUTES=8
TITLE="Gateway API: HTTPRoute và mirror"
DOC=https://istio.io/latest/docs/tasks/traffic-management/ingress/gateway-api/
read -rd '' TASK <<'EOF'
Use the Kubernetes Gateway API (not the Istio Gateway) in the namespace shop:

1. Create the Gateway public with the gateway class istio and an HTTP listener on port 80 for the host pay.example.com. Only routes from the same namespace may attach.
2. Create the HTTPRoute pay: requests go 80% to the Service pay-v1 and 20% to pay-v2, both on port 80.
3. Add the response header x-served-by: mesh to all responses.
4. Send a copy of every request to the Service pay-audit, port 8000.
EOF
read -rd '' HINT <<'EOF'
Header trả về: filter `ResponseHeaderModifier`. Bản sao: filter `RequestMirror`.
Xem trạng thái: `kubectl -n shop get gtw public -o yaml`, tìm Programmed và address.
EOF
read -rd '' WHY <<'EOF'
Với Gateway API, Istio tự tạo Deployment và Service cho Gateway ngay trong namespace đó, không dùng istio-ingressgateway.
Request sao chép là gửi rồi quên: phản hồi của pay-audit bị bỏ, nên app chính không bị ảnh hưởng.
EOF
setup() {
  need_istio; mesh_ns shop; bin shop; web shop pay v1; web shop pay v2; client shop
  local v; for v in v1 v2; do apply <<Y
apiVersion: v1
kind: Service
metadata: {name: pay-$v, namespace: shop}
spec: {selector: {app: pay, version: $v}, ports: [{name: http, port: 80, targetPort: 8080}]}
Y
  done
  apply <<Y
apiVersion: v1
kind: Service
metadata: {name: pay-audit, namespace: shop}
spec: {selector: {app: httpbin}, ports: [{name: http, port: 8000, targetPort: 8080}]}
Y
  ready shop
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: public
  namespace: shop
spec:
  gatewayClassName: istio
  listeners:
  - name: http
    port: 80
    protocol: HTTP
    hostname: pay.example.com
    allowedRoutes:
      namespaces: {from: Same}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: pay
  namespace: shop
spec:
  parentRefs:
  - name: public
  hostnames: ["pay.example.com"]
  rules:
  - filters:
    - type: ResponseHeaderModifier
      responseHeaderModifier:
        set:
        - {name: x-served-by, value: mesh}
    - type: RequestMirror
      requestMirror:
        backendRef: {name: pay-audit, port: 8000}
    backendRefs:
    - {name: pay-v1, port: 80, weight: 80}
    - {name: pay-v2, port: 80, weight: 20}
EOF
kubectl -n shop wait --for=condition=Programmed gtw/public --timeout=90s
}
A() { jp '{.status.addresses[0].value}' -n shop gtw public; }
split() { local n; n=$(many 60 curl -s -m 5 -H 'Host: pay.example.com' "http://$(A)/" | grep -c v2); [ "$n" -ge 3 ] && [ "$n" -le 25 ]; }
mirrored() {
  local t="m$RANDOM$RANDOM"; curl -s -m 5 -H 'Host: pay.example.com' "http://$(A)/$t" >/dev/null; sleep 2
  kubectl -n shop logs deploy/httpbin -c istio-proxy --tail=200 | grep -q "$t"
}
check() {
  want "Gateway Programmed" is True jp '{.status.conditions[?(@.type=="Programmed")].status}' -n shop gtw public
  want "Dùng class istio" is istio jp '{.spec.gatewayClassName}' -n shop gtw public
  want "Gọi được pay" has '^pay v' curl -s -m 5 -H 'Host: pay.example.com' "http://$(A)/"
  want "Có header x-served-by: mesh" has 'x-served-by: mesh' curl -si -m 5 -H 'Host: pay.example.com' "http://$(A)/"
  want "Khoảng 20% tới v2 (60 lần gọi)" split
  want "pay-audit nhận bản sao" mirrored
}
