DOMAIN=service MINUTES=9
TITLE="Gateway API: route theo path, header, tỷ lệ"
DOC=https://gateway-api.sigs.k8s.io/guides/http-routing/
read -rd '' TASK <<'EOF'
Create the Gateway edge in the namespace infra with the class cilium: HTTP, port 80, host *.shop.example. Only namespaces with the label edge=allowed may attach routes.

Create the HTTPRoute web in the namespace store for www.shop.example:
1. /api and everything below goes to the Service api, and the prefix /api is removed.
2. Requests with the header x-beta: on go to web-v2.
3. All other requests: 75% to web-v1 and 25% to web-v2.

The Services listen on port 80. Label the namespace store as needed.
EOF
read -rd '' HINT <<'EOF'
`allowedRoutes.namespaces.from: Selector`. HTTPRoute ở namespace khác thì `parentRefs` phải có `namespace`.
Bỏ tiền tố: filter `URLRewrite` với `replacePrefixMatch: /`.
EOF
read -rd '' WHY <<'EOF'
Bên hạ tầng giữ Gateway, bên app giữ HTTPRoute. `allowedRoutes` là chỗ bên hạ tầng quyết định ai được gắn vào.
Route không gắn được thì xem `status.parents[].conditions`: Accepted và ResolvedRefs nói rõ lý do.
EOF
setup() { reset_all; lb_pool; new_ns infra store; web store web-v1; web store web-v2; bin store api; ready store; }
solve() {
kubectl label namespace store edge=allowed
kubectl apply -f - <<'EOF'
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: edge
  namespace: infra
spec:
  gatewayClassName: cilium
  listeners:
  - name: http
    port: 80
    protocol: HTTP
    hostname: "*.shop.example"
    allowedRoutes:
      namespaces:
        from: Selector
        selector:
          matchLabels: {edge: allowed}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: web
  namespace: store
spec:
  parentRefs:
  - {name: edge, namespace: infra}
  hostnames: ["www.shop.example"]
  rules:
  - matches:
    - path: {type: PathPrefix, value: /api}
    filters:
    - type: URLRewrite
      urlRewrite:
        path: {type: ReplacePrefixMatch, replacePrefixMatch: /}
    backendRefs:
    - {name: api, port: 80}
  - matches:
    - headers:
      - {name: x-beta, value: "on"}
    backendRefs:
    - {name: web-v2, port: 80}
  - backendRefs:
    - {name: web-v1, port: 80, weight: 75}
    - {name: web-v2, port: 80, weight: 25}
EOF
kubectl -n infra wait --for=condition=Programmed gateway/edge --timeout=90s
}
A() { jp '{.status.addresses[0].value}' -n infra gtw edge; }
g() { curl -s -m 5 -H 'Host: www.shop.example' "http://$(A)$1" "${@:2}"; }
split() { local n; n=$(many 60 g / | grep -c v2); [ "$n" -ge 5 ] && [ "$n" -le 28 ]; }
check() {
  want "Gateway Programmed" is True jp '{.status.conditions[?(@.type=="Programmed")].status}' -n infra gtw edge
  want "Chỉ namespace có nhãn edge=allowed" is "Selector allowed" jp '{.spec.listeners[0].allowedRoutes.namespaces.from} {.spec.listeners[0].allowedRoutes.namespaces.selector.matchLabels.edge}' -n infra gtw edge
  want "Route được nhận" is True jp '{.status.parents[0].conditions[?(@.type=="Accepted")].status}' -n store httproute web
  want "/api/status/204 tới api, đã bỏ /api" is 204 code -H 'Host: www.shop.example' "http://$(A)/api/status/204"
  want "x-beta: on tới web-v2" has '^web-v2' g / -H 'x-beta: on'
  want "Khoảng 25% tới web-v2 (60 lần gọi)" split
}
