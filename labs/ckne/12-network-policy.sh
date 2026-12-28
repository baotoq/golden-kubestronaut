DOMAIN=security MINUTES=9
TITLE="NetworkPolicy: chặn mặc định, mở đúng chỗ"
DOC=https://kubernetes.io/docs/concepts/services-networking/network-policies/
read -rd '' TASK <<'EOF'
The namespace vault has the Services api and db. Use only Kubernetes NetworkPolicy objects in vault.

1. default-deny: block all incoming and outgoing traffic of all pods.
2. allow-dns: all pods may use DNS in kube-system (UDP and TCP 53).
3. api: api accepts traffic only from pods app=web in namespaces with the label team=shop, on port 8080. api may connect only to db on port 8080.
4. db: db accepts traffic only from api, on port 8080.
EOF
read -rd '' HINT <<'EOF'
`namespaceSelector` và `podSelector` nằm trong cùng một phần tử của `from` là "và". Tách thành hai phần tử là "hoặc".
Port trong policy là cổng của pod (8080), không phải cổng của Service (80).
EOF
read -rd '' WHY <<'EOF'
Chặn egress mà quên mở DNS thì mọi thứ đều hỏng vì không phân giải được tên. Luôn đi kèm nhau.
Kết nối api tới db cần mở hai đầu: egress của api và ingress của db. Các policy cộng dồn, không có thứ tự.
EOF
setup() { reset_all; new_ns vault shop spy; kubectl label ns shop team=shop; client vault api; client vault db
  local n; for n in api db; do kubectl -n vault delete deploy $n; bin vault $n
  kubectl -n vault patch deploy $n --type=json -p "[{\"op\":\"add\",\"path\":\"/spec/template/spec/containers/-\",\"value\":{\"name\":\"shell\",\"image\":\"$SHOOT\",\"command\":[\"sleep\",\"infinity\"]}}]"; done
  client shop web; client shop cron; client spy web; ready vault; ready shop; ready spy; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: default-deny, namespace: vault}
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: allow-dns, namespace: vault}
spec:
  podSelector: {}
  policyTypes: [Egress]
  egress:
  - to:
    - namespaceSelector:
        matchLabels: {kubernetes.io/metadata.name: kube-system}
    ports:
    - {protocol: UDP, port: 53}
    - {protocol: TCP, port: 53}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: api, namespace: vault}
spec:
  podSelector:
    matchLabels: {app: api}
  policyTypes: [Ingress, Egress]
  ingress:
  - from:
    - namespaceSelector:
        matchLabels: {team: shop}
      podSelector:
        matchLabels: {app: web}
    ports: [{port: 8080}]
  egress:
  - to:
    - podSelector:
        matchLabels: {app: db}
    ports: [{port: 8080}]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: db, namespace: vault}
spec:
  podSelector:
    matchLabels: {app: db}
  policyTypes: [Ingress]
  ingress:
  - from:
    - podSelector:
        matchLabels: {app: api}
    ports: [{port: 8080}]
EOF
}
q() { sh_in "$1" "$2" curl -s -o /dev/null -m 2 -w '%{http_code}' "$3"; }
check() {
  want "Có 4 policy" has '^4$' sh -c 'kubectl -n vault get netpol --no-headers | wc -l'
  want "web của shop gọi được api" is 200 q shop web http://api.vault/get
  want "Pod khác trong shop bị chặn" is 000 q shop cron http://api.vault/get
  want "web ở namespace khác bị chặn" is 000 q spy web http://api.vault/get
  want "api gọi được db" is 200 q vault api http://db/get
  want "shop không gọi thẳng được db" is 000 q shop web http://db.vault/get
  want "db không gọi ngược được api" is 000 q vault db http://api/get
  want "api không ra được chỗ khác" is 000 q vault api http://kube-dns.kube-system:9153/metrics
  want "DNS trong vault vẫn chạy" has '^10\.96\.' sh_in vault db dig +short api.vault.svc.cluster.local
}
