DOMAIN=security MINUTES=9
TITLE="CiliumNetworkPolicy: theo HTTP và theo tên miền"
DOC=https://docs.cilium.io/en/stable/security/policy/language/
read -rd '' TASK <<'EOF'
Work in the namespace vault with CiliumNetworkPolicy objects.

1. Policy api-http: the pods app=api accept only GET /get and GET /status/... from the pods app=web, on port 8080. Everything else gets HTTP 403 or is dropped.
2. Policy web-egress: the pods app=web may connect only to
   - DNS in kube-system
   - the pods app=api on port 8080
   - the host updates.partner.example on port 80 (by name, not by IP)
EOF
read -rd '' HINT <<'EOF'
L7: `toPorts.rules.http` với method và path (regex). Tên miền: `toFQDNs.matchName`.
toFQDNs chỉ chạy khi luật DNS có `rules.dns`, để Cilium nhìn thấy câu trả lời DNS.
EOF
read -rd '' WHY <<'EOF'
Luật L7 đi qua Envoy của Cilium nên bị cấm sẽ trả 403. Bị cấm ở L3/L4 thì gói rơi, client bị timeout.
Cilium học IP của tên miền từ câu trả lời DNS. Thiếu `rules: dns` nó không thấy gì, nên toFQDNs không bao giờ khớp.
EOF
setup() {
  reset_all; outside >/work/outside-ip
  kubectl -n kube-system get cm coredns -o json | jq --arg ip "$(cat /work/outside-ip)" '.data.Corefile |= sub("\\.:53 \\{"; ".:53 {\n    hosts {\n        \($ip) updates.partner.example\n        fallthrough\n    }")' | kubectl apply -f -
  kubectl -n kube-system rollout restart deploy/coredns; kubectl -n kube-system rollout status deploy/coredns
  new_ns vault; bin vault api; client vault web; client vault cron; ready vault
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata: {name: api-http, namespace: vault}
spec:
  endpointSelector:
    matchLabels: {app: api}
  ingress:
  - fromEndpoints:
    - matchLabels: {app: web}
    toPorts:
    - ports:
      - {port: "8080", protocol: TCP}
      rules:
        http:
        - {method: GET, path: "/get"}
        - {method: GET, path: "/status/.*"}
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata: {name: web-egress, namespace: vault}
spec:
  endpointSelector:
    matchLabels: {app: web}
  egress:
  - toEndpoints:
    - matchLabels:
        io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - {port: "53", protocol: ANY}
      rules:
        dns:
        - matchPattern: "*"
  - toEndpoints:
    - matchLabels: {app: api}
    toPorts:
    - ports:
      - {port: "8080", protocol: TCP}
  - toFQDNs:
    - matchName: updates.partner.example
    toPorts:
    - ports:
      - {port: "80", protocol: TCP}
EOF
}
q() { sh_in vault "$1" curl -s -o /dev/null -m 3 -w '%{http_code}' "${@:2}"; }
check() {
  want "web GET /get được" is 200 q web http://api/get
  want "web GET /status/204 được" is 204 q web http://api/status/204
  want "web GET /headers bị 403" is 403 q web http://api/headers
  want "web POST /post bị 403" is 403 q web -X POST http://api/post
  want "cron không gọi được api" is 000 q cron http://api/get
  want "web ra được updates.partner.example" is 200 q web http://updates.partner.example/
  want "web không gọi được dịch vụ khác" is 000 q web http://kube-dns.kube-system:9153/metrics
  want "Không ghi cứng IP" hasnt "$(cat /work/outside-ip)" kubectl -n vault get cnp -o yaml
}
