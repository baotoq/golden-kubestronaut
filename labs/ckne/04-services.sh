DOMAIN=service MINUTES=9
TITLE="Service L4: giữ IP nguồn, readiness, headless"
DOC=https://kubernetes.io/docs/tutorials/services/source-ip/
read -rd '' TASK <<'EOF'
The namespace store has the Deployment api (httpbin, container port 8080). LoadBalancer addresses are available in this cluster.

1. Create the Service api-public, type LoadBalancer, port 80. The app must see the real client IP.
2. The app needs a readiness probe: GET /status/200 on port 8080, every 2 seconds. Pods that are not ready must not get traffic.
3. Create the headless Service api-peers, port 8080, that returns the IPs of all pods, also of pods that are not ready.
4. Requests from one client IP to api-public must stay on the same pod for 10 minutes.
EOF
read -rd '' HINT <<'EOF'
Các trường của Service: `externalTrafficPolicy`, `sessionAffinity`, `sessionAffinityConfig`, `publishNotReadyAddresses`, `clusterIP: None`.
EOF
read -rd '' WHY <<'EOF'
`externalTrafficPolicy: Local` giữ IP nguồn vì node không chuyển gói sang node khác nên không phải đổi IP. Đổi lại, node không có pod thì không nhận traffic.
Readiness probe quyết định pod có nằm trong danh sách nhận traffic hay không. `publishNotReadyAddresses` hay dùng cho StatefulSet cần tìm nhau lúc khởi động.
EOF
setup() { reset_all; lb_pool; new_ns store; bin store api; kubectl -n store delete svc api; kubectl -n store scale deploy api --replicas=3; client store; ready store; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: api-public
  namespace: store
spec:
  type: LoadBalancer
  externalTrafficPolicy: Local
  sessionAffinity: ClientIP
  sessionAffinityConfig:
    clientIP: {timeoutSeconds: 600}
  selector: {app: api}
  ports:
  - {name: http, port: 80, targetPort: 8080}
---
apiVersion: v1
kind: Service
metadata:
  name: api-peers
  namespace: store
spec:
  clusterIP: None
  publishNotReadyAddresses: true
  selector: {app: api}
  ports:
  - {name: http, port: 8080}
EOF
kubectl -n store patch deployment api --type=json -p '[{"op":"add","path":"/spec/template/spec/containers/0/readinessProbe",
  "value":{"httpGet":{"path":"/status/200","port":8080},"periodSeconds":2}}]'
kubectl -n store rollout status deployment api
}
LB() { jp '{.status.loadBalancer.ingress[0].ip}' -n store svc api-public; }
myip() { hostname -I | tr ' ' '\n' | head -1; }
check() {
  want "api-public có địa chỉ ngoài" has '^[0-9]+\.' LB
  want "Gọi được từ ngoài cụm" is 200 code "http://$(LB)/get"
  want "App thấy đúng IP của máy gọi ($(myip))" has "$(myip)" curl -s -m 5 "http://$(LB)/ip"
  want "Có readiness probe" is "/status/200 2" jp '{.spec.template.spec.containers[0].readinessProbe.httpGet.path} {.spec.template.spec.containers[0].readinessProbe.periodSeconds}' -n store deploy api
  want "Giữ khách ở cùng pod 600 giây" is "ClientIP 600" jp '{.spec.sessionAffinity} {.spec.sessionAffinityConfig.clientIP.timeoutSeconds}' -n store svc api-public
  want "api-peers là headless" is None jp '{.spec.clusterIP}' -n store svc api-peers
  want "api-peers gồm cả pod chưa ready" is true jp '{.spec.publishNotReadyAddresses}' -n store svc api-peers
  want "DNS của api-peers trả về 3 IP" has '^3$' sh_in store client sh -c 'dig +short api-peers.store.svc.cluster.local | wc -l'
}
