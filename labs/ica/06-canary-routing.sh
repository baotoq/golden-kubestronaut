DOMAIN=traffic MINUTES=8
TITLE="Chia traffic theo header và theo tỷ lệ"
DOC=https://istio.io/latest/docs/tasks/traffic-management/traffic-shifting/
read -rd '' TASK <<'EOF'
In the namespace shop, the Service cart has two versions (pod labels version=v1 and version=v2).
Traffic comes from inside the mesh (pod client).

1. Create the DestinationRule cart with the subsets v1 and v2.
2. Create the VirtualService cart:
   - requests with the header x-tester: yes always go to v2
   - all other requests: 90% to v1, 10% to v2
EOF
read -rd '' HINT <<'EOF'
Header dùng `match.headers.<tên>.exact`. Giá trị `yes` trong YAML phải có ngoặc kép.
Gọi thử: `kubectl -n shop exec deploy/client -c curl -- curl -s http://cart`
EOF
read -rd '' WHY <<'EOF'
Subset khai ở DestinationRule, tỷ lệ khai ở VirtualService. Thiếu DestinationRule thì route tới subset trả 503.
YAML đọc `yes` không ngoặc là true, nên phải viết "yes".
EOF
setup() { need_istio; mesh_ns shop; web shop cart v1; web shop cart v2; client shop; ready shop; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata:
  name: cart
  namespace: shop
spec:
  host: cart
  subsets:
  - name: v1
    labels: {version: v1}
  - name: v2
    labels: {version: v2}
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: cart
  namespace: shop
spec:
  hosts: ["cart"]
  http:
  - match:
    - headers:
        x-tester: {exact: "yes"}
    route:
    - destination: {host: cart, subset: v2}
  - route:
    - destination: {host: cart, subset: v1}
      weight: 90
    - destination: {host: cart, subset: v2}
      weight: 10
EOF
}
v2share() { local n; n=$(kubectl -n shop exec deploy/client -c curl -- sh -c 'for i in $(seq 100); do curl -s -m 3 http://cart; done' | grep -c v2); [ "$n" -ge 1 ] && [ "$n" -le 25 ]; }
onlyv2() { ! many 10 from shop client -H 'x-tester: yes' http://cart | grep -v '^$' | grep -qv 'v2'; }
check() {
  want "DestinationRule có 2 subset" is "v1 v2" jp '{.spec.subsets[*].name}' -n shop dr cart
  want "Header x-tester: yes luôn tới v2" onlyv2
  want "Tỷ lệ khai đúng 90 và 10" has '(90.*10|10.*90)' jp '{.spec.http[*].route[*].weight}' -n shop vs cart
  want "100 lần gọi: khoảng 10% tới v2" v2share
}
