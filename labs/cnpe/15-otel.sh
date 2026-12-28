DOMAIN=observability MINUTES=11
TITLE="OpenTelemetry Collector: gom, lọc, chuyển tiếp"
DOC=https://opentelemetry.io/docs/collector/configuration/
read -rd '' TASK <<'EOF'
In the namespace otel the Deployment collector (OpenTelemetry Collector Contrib) reads its configuration from the ConfigMap collector, key config.yaml. An app sends traces to it with OTLP over HTTP on port 4318. Now the collector only prints them. Jaeger accepts OTLP gRPC at jaeger:4317 without TLS.

Change the configuration (and restart the collector):
1. Send the traces to Jaeger.
2. Remove the attribute user.email from every span before it leaves the collector.
3. Drop all spans with the name GET /healthz.
4. Make request metrics from the spans with the spanmetrics connector, and show them for Prometheus on port 8889.
5. Use memory_limiter as the first and batch as the last processor (limit 200 MiB, check every second).
EOF
read -rd '' HINT <<'EOF'
Processor: `attributes/pii` với `action: delete`, và `filter` với điều kiện `name == "GET /healthz"`.
Số liệu hiện ra sau khoảng một phút. Connector đứng ở exporters của pipeline traces và ở receivers của pipeline metrics. Exporter `prometheus` có `endpoint: 0.0.0.0:8889`.
EOF
read -rd '' WHY <<'EOF'
Khai báo ở receivers, processors, exporters thôi thì chưa chạy. Phải ghi tên vào `service.pipelines`, và thứ tự processors ở đó là thứ tự chạy.
memory_limiter đứng đầu để từ chối sớm khi thiếu bộ nhớ. batch đứng cuối để chỉ gom những gì còn lại sau khi lọc.
Collector bản mới khuyên gom lô ngay ở exporter thay cho processor `batch`. `batch` vẫn chạy và vẫn hay gặp.
Xóa dữ liệu cá nhân tại Collector thì không phải sửa từng app.
EOF
setup() {
  only; new_ns otel
  apply <<'Y'
apiVersion: v1
kind: ConfigMap
metadata: {name: collector, namespace: otel}
data:
  config.yaml: |
    receivers:
      otlp:
        protocols:
          http: {endpoint: 0.0.0.0:4318}
    exporters:
      debug: {}
    service:
      pipelines:
        traces:
          receivers: [otlp]
          exporters: [debug]
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: collector, namespace: otel}
spec:
  selector: {matchLabels: {app: collector}}
  template:
    metadata: {labels: {app: collector}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: otel, image: otel/opentelemetry-collector-contrib:0.167.0, args: [--config=/etc/otel/config.yaml], volumeMounts: [{name: c, mountPath: /etc/otel}]}]
      volumes: [{name: c, configMap: {name: collector}}]
---
apiVersion: v1
kind: Service
metadata: {name: collector, namespace: otel}
spec: {selector: {app: collector}, ports: [{name: otlp, port: 4318}, {name: metrics, port: 8889}]}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: jaeger, namespace: otel}
spec:
  selector: {matchLabels: {app: jaeger}}
  template:
    metadata: {labels: {app: jaeger}}
    spec: {containers: [{name: jaeger, image: jaegertracing/jaeger:2.23.0}]}
---
apiVersion: v1
kind: Service
metadata: {name: jaeger, namespace: otel}
spec: {type: LoadBalancer, selector: {app: jaeger}, ports: [{name: ui, port: 16686}, {name: otlp, port: 4317}]}
Y
  apply <<'Y'
apiVersion: v1
kind: ConfigMap
metadata: {name: shop, namespace: otel}
data:
  app.py: |
    import json, os, time, urllib.request
    def attr(k, v): return {"key": k, "value": {"stringValue": v}}
    def span(name):
        t = time.time_ns()
        return {"traceId": os.urandom(16).hex(), "spanId": os.urandom(8).hex(), "name": name, "kind": 2,
                "startTimeUnixNano": str(t - 20_000_000), "endTimeUnixNano": str(t), "attributes": [attr("user.email", "an@example.com")]}
    while True:
        body = {"resourceSpans": [{"resource": {"attributes": [attr("service.name", "shop")]}, "scopeSpans": [{"spans": [span("POST /pay"), span("GET /healthz")]}]}]}
        try: urllib.request.urlopen(urllib.request.Request("http://collector:4318/v1/traces", json.dumps(body).encode(), {"Content-Type": "application/json"}), timeout=2).read()
        except Exception as e: print(e, flush=True)
        time.sleep(0.5)
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: shop, namespace: otel}
spec:
  selector: {matchLabels: {app: shop}}
  template:
    metadata: {labels: {app: shop}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: app, image: python:3.14-alpine, command: [python, /app/app.py], volumeMounts: [{name: app, mountPath: /app}]}]
      volumes: [{name: app, configMap: {name: shop}}]
Y
  ready otel
}
solve() {
cat > /work/config.yaml <<'EOF'
receivers:
  otlp:
    protocols:
      http: {endpoint: 0.0.0.0:4318}
processors:
  memory_limiter: {check_interval: 1s, limit_mib: 200}
  filter:
    error_mode: ignore
    traces:
      span: ['name == "GET /healthz"']
  attributes/pii:
    actions:
    - {key: user.email, action: delete}
  batch: {}
connectors:
  spanmetrics: {}
exporters:
  otlp_grpc/jaeger:
    endpoint: jaeger:4317
    tls: {insecure: true}
  prometheus: {endpoint: 0.0.0.0:8889}
service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [memory_limiter, filter, attributes/pii, batch]
      exporters: [otlp_grpc/jaeger, spanmetrics]
    metrics:
      receivers: [spanmetrics]
      exporters: [prometheus]
EOF
kubectl -n otel create configmap collector --from-file=config.yaml=/work/config.yaml --dry-run=client -o yaml | kubectl apply -f -
kubectl -n otel rollout restart deployment collector
kubectl -n otel rollout status deployment collector
}
J() { curl -s -m 5 "http://$(jp '{.status.loadBalancer.ingress[0].ip}' -n otel svc jaeger):16686/api/v3/$1"; }
cfg() { jp '{.data.config\.yaml}' -n otel cm collector | yq "$1"; }
clean() { J "traces?query.service_name=shop&query.search_depth=20&query.start_time_min=$(date -u -d '-1 min' +%FT%TZ)&query.start_time_max=$(date -u +%FT%TZ)" | jq -e '[.result.resourceSpans[].scopeSpans[].spans[]] | length > 0 and all(.[]; .name != "GET /healthz" and all(.attributes[]?; .key != "user.email"))'; }
met() { kubectl -n otel get --raw /api/v1/namespaces/otel/services/collector:8889/proxy/metrics; }
check() {
  WAIT=60 want "Jaeger nhận trace của POST /pay" has 'POST /pay' J 'operations?service=shop'
  want "Jaeger không có user.email và không có /healthz" clean
  WAIT=100 want "Có số liệu tạo từ span" has 'calls_total.*POST /pay' met
  want "Số liệu không đếm /healthz" hasnt healthz met
  want "memory_limiter đứng đầu, batch đứng cuối" has '^memory_limiter batch$' cfg '.service.pipelines.traces.processors | .[0] + " " + .[-1]'
  want "Giới hạn 200 MiB, kiểm tra mỗi giây" is "200 1s" cfg '.processors.memory_limiter | (.limit_mib | tostring) + " " + .check_interval'
}
