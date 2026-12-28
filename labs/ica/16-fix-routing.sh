DOMAIN=troubleshooting MINUTES=9
TITLE="Sửa cấu hình route bị sai"
DOC=https://istio.io/latest/docs/ops/diagnostic-tools/istioctl-analyze/
read -rd '' TASK <<'EOF'
The app at http://shop.example.com on istio-ingressgateway does not work. The objects are in the namespace shop: Gateway shop-gw, VirtualService shop, DestinationRule cart, Service cart.

Fix the objects so that:
1. http://shop.example.com/ answers "cart v2"
2. istioctl analyze -n shop reports no errors and no warnings

Do not delete objects and do not change the Deployment. There is more than one mistake.
EOF
read -rd '' HINT <<'EOF'
Bắt đầu bằng `istioctl analyze -n shop`. Rồi so: selector của Gateway với nhãn pod gateway, tên gateway trong VirtualService, subset với nhãn pod.
EOF
read -rd '' WHY <<'EOF'
Ba lỗi: Gateway chọn nhãn không pod nào có, VirtualService trỏ tới gateway không tồn tại, subset v2 dùng nhãn sai.
404 thường là route hoặc host không khớp. 503 thường là subset không có pod nào.
EOF
setup() {
  need_istio; mesh_ns shop; web shop cart v1; web shop cart v2; ready shop
  apply <<'Y'
apiVersion: networking.istio.io/v1
kind: Gateway
metadata: {name: shop-gw, namespace: shop}
spec:
  selector: {istio: ingress-gateway}
  servers:
  - port: {number: 80, name: http, protocol: HTTP}
    hosts: ["shop.example.com"]
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata: {name: shop, namespace: shop}
spec:
  hosts: ["shop.example.com"]
  gateways: ["shop-gateway"]
  http:
  - route:
    - destination: {host: cart, subset: v2}
---
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata: {name: cart, namespace: shop}
spec:
  host: cart
  subsets:
  - {name: v1, labels: {version: v1}}
  - {name: v2, labels: {version: "2"}}
Y
}
solve() {
istioctl analyze -n shop || true
kubectl -n shop patch gateways.networking.istio.io shop-gw --type=merge -p '{"spec":{"selector":{"istio":"ingressgateway"}}}'
kubectl -n shop patch virtualservice shop --type=merge -p '{"spec":{"gateways":["shop-gw"]}}'
kubectl -n shop patch destinationrule cart --type=json -p '[{"op":"replace","path":"/spec/subsets/1/labels/version","value":"v2"}]'
istioctl analyze -n shop
}
check() {
  want "Trang trả về cart v2" has '^cart v2' curl -s -m 5 -H 'Host: shop.example.com' "http://$(GW)/"
  want "istioctl analyze không còn lỗi hay cảnh báo" hasnt '(Error|Warning) \[' istioctl analyze -n shop
  want "VirtualService vẫn dùng subset v2" is v2 jp '{.spec.http[0].route[0].destination.subset}' -n shop vs shop
}
