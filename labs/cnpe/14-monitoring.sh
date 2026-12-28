DOMAIN=observability MINUTES=10
TITLE="Đo ứng dụng và cảnh báo với Prometheus"
DOC=https://prometheus-operator.dev/docs/developer/getting-started/
read -rd '' TASK <<'EOF'
The Prometheus Operator runs in the namespace monitoring. The app shop in the namespace shop has the Service shop with metrics at /metrics on the port named web, but Prometheus does not scrape it. A client calls the app all the time, and some calls fail with the code 404.

1. Create the ServiceMonitor shop in the namespace shop: every 5 seconds.
2. Create the PrometheusRule shop with
   - the recording rule shop:error_ratio:rate1m: the part of the requests in the last minute with a code that is not 200 (0 to 1). The metric is http_requests_total with the label code.
   - the alert ShopErrors: the ratio is over 0.1 for 20 seconds, label severity=critical.
3. Wait until the alert fires.
Look at how this Prometheus selects its monitors and rules.
EOF
read -rd '' HINT <<'EOF'
`kubectl -n monitoring get prometheus -o yaml`, tìm `serviceMonitorSelector` và `ruleSelector`. Nhãn đó phải có trên đối tượng của mình.
Tạo xong phải đợi khoảng một phút Prometheus mới nhận cấu hình.
Giao diện web: địa chỉ LoadBalancer cổng 9090 (`kubectl -n monitoring get svc`).
EOF
read -rd '' WHY <<'EOF'
Lỗi hay gặp nhất với Prometheus Operator là thiếu nhãn mà Prometheus dùng để chọn, ở đây là `release: kps`. Tạo đúng ServiceMonitor mà thiếu nhãn thì không có báo lỗi gì.
`port` của ServiceMonitor là TÊN cổng trong Service, không phải số. Tính tỷ lệ thì chia hai tổng, đừng lấy trung bình của các tỷ lệ.
EOF
setup() {
  only monitoring; kubectl -n monitoring wait prometheus --all --for=condition=Available --timeout=180s; new_ns shop
  apply <<'Y'
apiVersion: v1
kind: ConfigMap
metadata: {name: app, namespace: shop}
data:
  app.py: |
    import http.server
    N = {200: 0, 404: 0}
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            code, out = 200, "ok"
            if self.path == "/metrics":
                out = "# TYPE http_requests_total counter\n" + "".join(f'http_requests_total{{code="{c}"}} {n}\n' for c, n in N.items())
            else:
                code = 404 if self.path == "/err" else 200; N[code] += 1
            self.send_response(code); self.send_header("Content-Type", "text/plain; version=0.0.4"); self.end_headers(); self.wfile.write(out.encode())
        def log_message(self, *a): pass
    http.server.ThreadingHTTPServer(("", 8080), H).serve_forever()
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: shop, namespace: shop}
spec:
  replicas: 2
  selector: {matchLabels: {app: shop}}
  template:
    metadata: {labels: {app: shop}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: app, image: python:3.14-alpine, command: [python, /app/app.py], ports: [{containerPort: 8080}], volumeMounts: [{name: app, mountPath: /app}]}]
      volumes: [{name: app, configMap: {name: app}}]
---
apiVersion: v1
kind: Service
metadata: {name: shop, namespace: shop, labels: {app: shop}}
spec: {selector: {app: shop}, ports: [{name: web, port: 80, targetPort: 8080}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: client, namespace: shop}
spec:
  selector: {matchLabels: {app: client}}
  template:
    metadata: {labels: {app: client}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: c, image: curlimages/curl:8.24.0, command: [sh, -c, "while true; do curl -so /dev/null http://shop/; curl -so /dev/null http://shop/; curl -so /dev/null http://shop/err; sleep 0.3; done"]}]
Y
  ready shop
}
solve() {
kubectl -n monitoring get prometheus -o jsonpath='{.items[0].spec.serviceMonitorSelector} {.items[0].spec.ruleSelector}{"\n"}'
kubectl apply -f - <<'EOF'
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: shop
  namespace: shop
  labels: {release: kps}
spec:
  selector:
    matchLabels: {app: shop}
  endpoints:
  - {port: web, path: /metrics, interval: 5s}
---
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: shop
  namespace: shop
  labels: {release: kps}
spec:
  groups:
  - name: shop
    rules:
    - record: shop:error_ratio:rate1m
      expr: |
        sum(rate(http_requests_total{namespace="shop",code!="200"}[1m]))
        / sum(rate(http_requests_total{namespace="shop"}[1m]))
    - alert: ShopErrors
      expr: shop:error_ratio:rate1m > 0.1
      for: 20s
      labels: {severity: critical}
      annotations: {summary: More than 10% of the shop requests fail}
EOF
}
pq() { curl -s -m 5 -G "http://$(jp '{.status.loadBalancer.ingress[0].ip}' -n monitoring svc kps-kube-prometheus-stack-prometheus):9090/api/v1/query" --data-urlencode "query=$1" | jq -r '.data.result[0].value[1]'; }
ratio() { awk "BEGIN{v=\"$(pq 'shop:error_ratio:rate1m')\"+0; exit !(v>0.2 && v<0.5)}"; }
check() {
  want "ServiceMonitor đo mỗi 5 giây" is "web 5s" jp '{.spec.endpoints[0].port} {.spec.endpoints[0].interval}' -n shop servicemonitor shop
  WAIT=150 want "Prometheus đo được 2 pod shop" is 2 pq 'count(up{namespace="shop",service="shop"} == 1)'
  WAIT=60 want "Tỷ lệ lỗi đúng (khoảng 0,33)" ratio
  WAIT=90 want "ShopErrors đang kêu, mức critical" is 1 pq 'count(ALERTS{alertname="ShopErrors",alertstate="firing",severity="critical"})'
}
