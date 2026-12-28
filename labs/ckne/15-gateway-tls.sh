DOMAIN=security MINUTES=10
TITLE="TLS cho Gateway API với cert-manager"
DOC=https://cert-manager.io/docs/usage/gateway/
read -rd '' TASK <<'EOF'
cert-manager is installed with Gateway API support. The ClusterIssuer lab-ca signs with a private CA (its certificate is in /work/ca.crt). The namespace store has the Service shop, port 80.

1. Create the Gateway secure in store, class cilium:
   - HTTPS on port 443 for shop.example.org. cert-manager must create the certificate by itself, in the Secret shop-tls.
   - HTTP on port 80 for the same host.
2. HTTPRoute shop: HTTPS requests go to the Service shop.
3. HTTPRoute redirect: HTTP requests get a 301 redirect to HTTPS.

Test: curl --cacert /work/ca.crt --resolve shop.example.org:443:<address> https://shop.example.org
EOF
read -rd '' HINT <<'EOF'
Annotation trên Gateway: `cert-manager.io/cluster-issuer`. Hai route phân biệt listener bằng `parentRefs.sectionName`.
Redirect: filter `RequestRedirect` với `scheme: https`, `statusCode: 301`.
EOF
read -rd '' WHY <<'EOF'
cert-manager đọc annotation rồi tạo Certificate cho từng listener TLS, dựa vào hostname và `certificateRefs`. Listener thiếu hostname thì nó bỏ qua.
Quên `sectionName` thì cả hai route gắn vào cả hai cổng, và HTTPS cũng bị redirect thành vòng lặp.
EOF
setup() {
  reset_all; lb_pool
  helm repo add jetstack https://charts.jetstack.io --force-update
  helm_up cert-manager jetstack/cert-manager -n cert-manager --version v1.22.0 --set crds.enabled=true --set config.gatewayAPI.enabled=true
  until apply <<'Y'
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata: {name: selfsigned}
spec: {selfSigned: {}}
---
apiVersion: cert-manager.io/v1
kind: Certificate
metadata: {name: lab-ca, namespace: cert-manager}
spec: {isCA: true, commonName: Lab CA, secretName: lab-ca, issuerRef: {name: selfsigned, kind: ClusterIssuer}}
---
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata: {name: lab-ca}
spec: {ca: {secretName: lab-ca}}
Y
  do sleep 2; done
  kubectl -n cert-manager wait --for=condition=Ready certificate/lab-ca --timeout=60s
  jp '{.data.tls\.crt}' -n cert-manager secret lab-ca | base64 -d >/work/ca.crt
  new_ns store; web store shop; ready store
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: secure
  namespace: store
  annotations:
    cert-manager.io/cluster-issuer: lab-ca
spec:
  gatewayClassName: cilium
  listeners:
  - name: https
    port: 443
    protocol: HTTPS
    hostname: shop.example.org
    tls:
      mode: Terminate
      certificateRefs:
      - name: shop-tls
  - name: http
    port: 80
    protocol: HTTP
    hostname: shop.example.org
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: shop
  namespace: store
spec:
  parentRefs:
  - {name: secure, sectionName: https}
  hostnames: ["shop.example.org"]
  rules:
  - backendRefs:
    - {name: shop, port: 80}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: redirect
  namespace: store
spec:
  parentRefs:
  - {name: secure, sectionName: http}
  hostnames: ["shop.example.org"]
  rules:
  - filters:
    - type: RequestRedirect
      requestRedirect: {scheme: https, statusCode: 301}
EOF
}
A() { jp '{.status.addresses[0].value}' -n store gtw secure; }
check() {
  want "cert-manager đã tạo chứng chỉ shop-tls" is True jp '{.status.conditions[?(@.type=="Ready")].status}' -n store certificate shop-tls
  WAIT=60 want "HTTPS chạy, chứng chỉ do CA của lab ký" has '^shop' curl -s -m 5 --cacert /work/ca.crt --resolve "shop.example.org:443:$(A)" https://shop.example.org
  want "HTTP trả 301" is 301 code -H 'Host: shop.example.org' "http://$(A)/"
  want "301 trỏ sang https" has 'location: https://shop\.example\.org' curl -si -m 5 -H 'Host: shop.example.org' "http://$(A)/"
}
