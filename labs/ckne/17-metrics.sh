DOMAIN=observability MINUTES=10
TITLE="Tìm lỗi mạng bằng metrics"
DOC=https://docs.cilium.io/en/stable/observability/metrics/
read -rd '' TASK <<'EOF'
Prometheus runs in the namespace monitoring (Service prometheus, port 9090, config in the ConfigMap prometheus). It already collects the Hubble metrics.

1. Add a scrape job named coredns for CoreDNS (Service kube-dns in kube-system, port 9153). Prometheus reloads after: kubectl -n monitoring rollout restart deployment prometheus
2. One namespace sends traffic that is dropped by a policy. Write a PromQL query that returns the drop rate over 2 minutes, summed by source_namespace, into /work/query.txt
3. Write the name of the namespace with the most drops into /work/noisy.txt

Query from the shell: curl -sG http://<prometheus address>:9090/api/v1/query --data-urlencode "query=$(cat /work/query.txt)"
EOF
read -rd '' HINT <<'EOF'
Metric của Hubble: `hubble_drop_total`. Bộ đếm luôn đi với `rate()`.
Lấy địa chỉ: `kubectl -n monitoring get svc prometheus` (cột EXTERNAL-IP).
EOF
read -rd '' WHY <<'EOF'
`rate()` trước, `sum by` sau. Đảo ngược thì khi một pod khởi động lại, bộ đếm về 0 sẽ làm số liệu sai.
Nhãn `reason` của hubble_drop_total cho biết vì sao rơi, ví dụ POLICY_DENIED.
EOF
setup() {
  reset_all; lb_pool; new_ns monitoring quiet loud target; web target api
  apply <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: api, namespace: target}
spec: {podSelector: {matchLabels: {app: api}}, policyTypes: [Ingress], ingress: [{from: [{namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: quiet}}}]}]}
---
apiVersion: v1
kind: ConfigMap
metadata: {name: prometheus, namespace: monitoring}
data:
  prometheus.yml: |
    global: {scrape_interval: 5s}
    scrape_configs:
    - job_name: hubble
      kubernetes_sd_configs: [{role: node}]
      relabel_configs:
      - source_labels: [__meta_kubernetes_node_address_InternalIP]
        target_label: __address__
        replacement: $1:9965
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: lab-prometheus}
subjects: [{kind: ServiceAccount, name: default, namespace: monitoring}]
roleRef: {kind: ClusterRole, name: view, apiGroup: rbac.authorization.k8s.io}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: lab-nodes}
rules: [{apiGroups: [""], resources: [nodes], verbs: [get, list, watch]}]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: lab-nodes}
subjects: [{kind: ServiceAccount, name: default, namespace: monitoring}]
roleRef: {kind: ClusterRole, name: lab-nodes, apiGroup: rbac.authorization.k8s.io}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: prometheus, namespace: monitoring}
spec:
  selector: {matchLabels: {app: prometheus}}
  template:
    metadata: {labels: {app: prometheus}}
    spec:
      containers: [{name: prometheus, image: prom/prometheus:v3.9.1, ports: [{containerPort: 9090}], volumeMounts: [{name: c, mountPath: /etc/prometheus}]}]
      volumes: [{name: c, configMap: {name: prometheus}}]
---
apiVersion: v1
kind: Service
metadata: {name: prometheus, namespace: monitoring}
spec: {type: LoadBalancer, selector: {app: prometheus}, ports: [{port: 9090}]}
Y
  local n; for n in quiet:5 loud:0.3; do client "${n%:*}" caller
    kubectl -n "${n%:*}" patch deploy caller --type=json -p "[{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/command\",\"value\":[\"sh\",\"-c\",\"while true; do curl -s -m 0.5 -o /dev/null http://api.target; sleep ${n#*:}; done\"]}]"; done
  ready monitoring; ready quiet; ready loud; rm -f /work/query.txt /work/noisy.txt
}
solve() {
kubectl -n monitoring get configmap prometheus -o jsonpath='{.data.prometheus\.yml}' > /tmp/prometheus.yml
cat >> /tmp/prometheus.yml <<'EOF'
- job_name: coredns
  static_configs:
  - targets: [kube-dns.kube-system.svc:9153]
EOF
kubectl -n monitoring create configmap prometheus --from-file=/tmp/prometheus.yml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n monitoring rollout restart deployment prometheus
kubectl -n monitoring rollout status deployment prometheus
echo 'sum by (source_namespace) (rate(hubble_drop_total[2m]))' > /work/query.txt
sleep 30
P=http://$(kubectl -n monitoring get service prometheus -o jsonpath='{.status.loadBalancer.ingress[0].ip}'):9090
curl -sG $P/api/v1/query --data-urlencode "query=$(cat /work/query.txt)" | jq -r '.data.result | max_by(.value[1]|tonumber).metric.source_namespace' > /work/noisy.txt
}
pq() { curl -sG -m 5 "http://$(jp '{.status.loadBalancer.ingress[0].ip}' -n monitoring svc prometheus):9090/api/v1/query" --data-urlencode "query=$1" | jq -r "$2"; }
check() {
  want "Prometheus lấy được số liệu CoreDNS" is 1 pq 'max(up{job="coredns"})' '.data.result[0].value[1]'
  want "Câu truy vấn dùng rate trong 2 phút" has 'rate\(.*\[2m\]' cat /work/query.txt
  WAIT=45 want "Câu truy vấn chạy ra namespace loud" has '^loud$' pq "$(cat /work/query.txt 2>/dev/null)" '.data.result[].metric.source_namespace'
  want "Đúng namespace bị chặn nhiều nhất" is loud cat /work/noisy.txt
}
