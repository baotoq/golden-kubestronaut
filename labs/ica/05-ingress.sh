DOMAIN=traffic MINUTES=7
TITLE="Mở app ra ngoài bằng Gateway và VirtualService"
DOC=https://istio.io/latest/docs/tasks/traffic-management/ingress/ingress-control/
read -rd '' TASK <<'EOF'
Namespace shop has the Services cart and catalog, both on port 80.
Expose them through the default istio-ingressgateway, for the host shop.example.com, over HTTP on port 80:

- /cart and everything below it goes to cart
- every other path goes to catalog

Create the Gateway shop-gw and the VirtualService shop in the namespace shop.
Test: curl -H 'Host: shop.example.com' http://$(kubectl -n istio-system get svc istio-ingressgateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}')/cart
EOF
read -rd '' HINT <<'EOF'
Gateway chọn pod bằng `selector: {istio: ingressgateway}`. VirtualService nối vào Gateway qua `gateways`.
Các route `http` được xét từ trên xuống, route đầu tiên khớp sẽ được dùng.
EOF
read -rd '' WHY <<'EOF'
Gateway chỉ mở cổng và host. VirtualService mới quyết định traffic đi đâu.
Route không có `match` khớp mọi thứ nên phải nằm cuối. `hosts` ở hai bên phải khớp nhau, nếu không sẽ ra 404.
EOF
setup() { need_istio; mesh_ns shop; web shop cart v1; web shop catalog v1; ready shop; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: Gateway
metadata:
  name: shop-gw
  namespace: shop
spec:
  selector:
    istio: ingressgateway
  servers:
  - port: {number: 80, name: http, protocol: HTTP}
    hosts: ["shop.example.com"]
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: shop
  namespace: shop
spec:
  hosts: ["shop.example.com"]
  gateways: ["shop-gw"]
  http:
  - match:
    - uri: {prefix: /cart}
    route:
    - destination: {host: cart, port: {number: 80}}
  - route:
    - destination: {host: catalog, port: {number: 80}}
EOF
}
check() {
  want "Có Gateway shop-gw" kubectl -n shop get gateways.networking.istio.io shop-gw
  want "Có VirtualService shop" kubectl -n shop get vs shop
  want "/cart tới cart" has '^cart v1' curl -s -m 5 -H 'Host: shop.example.com' "http://$(GW)/cart"
  want "/cart/42 tới cart" has '^cart v1' curl -s -m 5 -H 'Host: shop.example.com' "http://$(GW)/cart/42"
  want "/ tới catalog" has '^catalog v1' curl -s -m 5 -H 'Host: shop.example.com' "http://$(GW)/"
  want "Host khác bị 404" is 404 code -H 'Host: other.example.com' "http://$(GW)/cart"
}
