DOMAIN=traffic MINUTES=12
TITLE="Đi ra ngoài qua egress gateway"
DOC=https://istio.io/latest/docs/tasks/traffic-management/egress/egress-gateway/
read -rd '' TASK <<'EOF'
The partner API answers at http://api.partner.example (port 80). It runs outside the mesh; its address is in the file /work/partner-ip.
Do the work in the namespace shop.

1. Create the ServiceEntry partner so that the mesh knows the host api.partner.example, with that static address.
2. Route all calls from the mesh to this host through istio-egressgateway in istio-system. Create the Gateway partner-egress and the VirtualService partner.

Test: kubectl -n shop exec deploy/client -c curl -- curl -s http://api.partner.example
EOF
read -rd '' HINT <<'EOF'
ServiceEntry: `location: MESH_EXTERNAL`, `resolution: STATIC`, có `endpoints`. Thêm `addresses` không bắt buộc.
VirtualService cần 2 route: từ `mesh` tới egress gateway, và từ Gateway partner-egress ra ngoài. Phân biệt bằng `match.gateways`.
EOF
read -rd '' WHY <<'EOF'
Traffic đi hai chặng nên VirtualService có hai luật: chặng một áp cho sidecar (`mesh`), chặng hai áp cho egress gateway.
Quên ghi `mesh` trong `gateways` thì sidecar không áp luật này, và traffic đi thẳng ra ngoài.
EOF
setup() {
  need_istio; mesh_ns shop; client shop; plain_ns partner; web partner api v1; ready shop; ready partner
  jp '{.items[0].status.podIP}' -n partner pod >/work/partner-ip
  apply <<Y
apiVersion: v1
kind: Service
metadata: {name: outside, namespace: partner}
spec: {selector: {app: none}, ports: [{port: 80}]}
Y
  # cổng 80 của "đối tác": sửa app nghe thẳng cổng 80
  kubectl -n partner patch deploy api-v1 --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/args","value":["-text=partner ok","-listen=:80"]}]'
  kubectl -n partner patch svc api -p '{"spec":{"ports":[{"name":"http","port":80,"targetPort":80}]}}'
  kubectl -n partner rollout status deploy api-v1; sleep 2
  jp '{.items[0].status.podIP}' -n partner pod --field-selector=status.phase=Running >/work/partner-ip
  apply <<Y
apiVersion: networking.istio.io/v1
kind: Sidecar
metadata: {name: default, namespace: shop}
spec: {outboundTrafficPolicy: {mode: REGISTRY_ONLY}}
Y
  # tên miền này không có trong DNS thật, nên thêm vào hosts của pod client
  kubectl -n shop patch deploy client -p '{"spec":{"template":{"spec":{"hostAliases":[{"ip":"240.240.0.10","hostnames":["api.partner.example"]}]}}}}'
  kubectl -n shop rollout status deploy client
}
solve() {
IP=$(cat /work/partner-ip)
kubectl apply -f - <<EOF
apiVersion: networking.istio.io/v1
kind: ServiceEntry
metadata:
  name: partner
  namespace: shop
spec:
  hosts: ["api.partner.example"]
  location: MESH_EXTERNAL
  ports:
  - {number: 80, name: http, protocol: HTTP}
  resolution: STATIC
  endpoints:
  - address: $IP
---
apiVersion: networking.istio.io/v1
kind: Gateway
metadata:
  name: partner-egress
  namespace: shop
spec:
  selector:
    istio: egressgateway
  servers:
  - port: {number: 80, name: http, protocol: HTTP}
    hosts: ["api.partner.example"]
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: partner
  namespace: shop
spec:
  hosts: ["api.partner.example"]
  gateways: ["mesh", "partner-egress"]
  http:
  - match:
    - gateways: ["mesh"]
      port: 80
    route:
    - destination:
        host: istio-egressgateway.istio-system.svc.cluster.local
        port: {number: 80}
  - match:
    - gateways: ["partner-egress"]
      port: 80
    route:
    - destination:
        host: api.partner.example
        port: {number: 80}
EOF
}
via_gw() {
  local t="lab-$RANDOM$RANDOM"
  from shop client "http://api.partner.example/$t" >/dev/null; sleep 2
  kubectl -n istio-system logs deploy/istio-egressgateway --tail=200 | grep -q "$t"
}
check() {
  want "ServiceEntry đúng host" has 'api\.partner\.example' jp '{.spec.hosts}' -n shop se partner
  want "Dịch vụ nằm ngoài mesh" is MESH_EXTERNAL jp '{.spec.location}' -n shop se partner
  want "Gọi được API đối tác" has 'partner ok' from shop client http://api.partner.example
  want "Traffic đi qua egress gateway (thấy trong access log)" via_gw
}
