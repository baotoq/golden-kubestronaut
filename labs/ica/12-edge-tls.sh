DOMAIN=security MINUTES=10
TITLE="TLS ở cổng vào: SIMPLE, redirect và mutual"
DOC=https://istio.io/latest/docs/tasks/traffic-management/ingress/secure-ingress/
read -rd '' TASK <<'EOF'
Certificates are in /work/tls: shop.crt and shop.key (shop.example.com), admin.crt and admin.key (admin.example.com), ca.crt (the CA), client.crt and client.key (a client certificate).
The namespace shop has the Services cart and admin, port 80. Create one Gateway named secure in shop, on istio-ingressgateway:

1. https://shop.example.com (443) with server TLS, routed to cart. Use the TLS secret lab-shop.
2. http://shop.example.com (80) redirects to HTTPS.
3. https://admin.example.com (443) with mutual TLS, routed to admin. Only clients with a certificate from the CA may connect. Use the secret lab-admin.

Test: curl --cacert /work/tls/ca.crt --resolve shop.example.com:443:<gateway IP> https://shop.example.com/
EOF
read -rd '' HINT <<'EOF'
Secret phải nằm cùng namespace với pod của ingress gateway (istio-system).
Secret cho MUTUAL cần thêm khóa `ca.crt`: `kubectl create secret generic ... --from-file=tls.crt=... --from-file=tls.key=... --from-file=ca.crt=...`
EOF
read -rd '' WHY <<'EOF'
`credentialName` được đọc ở namespace của gateway, không phải namespace của app. Đây là lỗi hay gặp nhất.
SIMPLE: chỉ server có chứng chỉ. MUTUAL: client cũng phải đưa chứng chỉ, và gateway cần CA để kiểm tra.
EOF
setup() {
  need_istio; mesh_ns shop; web shop cart v1; web shop admin v1; ready shop
  mkdir -p /work/tls; cd /work/tls
  openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=Lab CA" -keyout ca.key -out ca.crt
  local n; for n in shop admin client; do
    openssl req -newkey rsa:2048 -nodes -subj "/CN=$n.example.com" -keyout $n.key -out $n.csr
    openssl x509 -req -in $n.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -out $n.crt -extfile <(echo "subjectAltName=DNS:$n.example.com")
  done
}
solve() {
cd /work/tls
kubectl -n istio-system create secret tls lab-shop --cert=shop.crt --key=shop.key
kubectl -n istio-system create secret generic lab-admin \
  --from-file=tls.crt=admin.crt --from-file=tls.key=admin.key --from-file=ca.crt=ca.crt
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: Gateway
metadata:
  name: secure
  namespace: shop
spec:
  selector:
    istio: ingressgateway
  servers:
  - port: {number: 443, name: https-shop, protocol: HTTPS}
    hosts: ["shop.example.com"]
    tls: {mode: SIMPLE, credentialName: lab-shop}
  - port: {number: 80, name: http, protocol: HTTP}
    hosts: ["shop.example.com"]
    tls: {httpsRedirect: true}
  - port: {number: 443, name: https-admin, protocol: HTTPS}
    hosts: ["admin.example.com"]
    tls: {mode: MUTUAL, credentialName: lab-admin}
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: shop
  namespace: shop
spec:
  hosts: ["shop.example.com"]
  gateways: ["secure"]
  http:
  - route:
    - destination: {host: cart, port: {number: 80}}
---
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: admin
  namespace: shop
spec:
  hosts: ["admin.example.com"]
  gateways: ["secure"]
  http:
  - route:
    - destination: {host: admin, port: {number: 80}}
EOF
}
tls() { local h=$1; shift; curl -s -m 5 --cacert /work/tls/ca.crt --resolve "$h.example.com:443:$(GW)" "https://$h.example.com/" "$@"; }
check() {
  want "HTTPS shop tới cart, đúng chứng chỉ" has '^cart v1' tls shop
  want "HTTP bị chuyển sang HTTPS (301)" is 301 code -H 'Host: shop.example.com' "http://$(GW)/"
  want "admin: có chứng chỉ client thì vào được" has '^admin v1' tls admin --cert /work/tls/client.crt --key /work/tls/client.key
  want "admin: không có chứng chỉ thì bị từ chối" fails tls admin
}
