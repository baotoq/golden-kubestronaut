DOMAIN=observability MINUTES=10
TITLE="Tìm service chậm bằng tracing"
DOC=https://istio.io/latest/docs/tasks/observability/distributed-tracing/telemetry-api/
read -rd '' TASK <<'EOF'
The app in the namespace trace has the services front, orders, stock and price. front calls orders, orders calls stock and price. A request to http://front takes more than a second.
Istio runs here, with the tracing provider jaeger. Jaeger is in the namespace tracing (Service jaeger, port 16686).

1. Turn on tracing for the namespace trace: the Telemetry object trace, provider jaeger, 100% of the requests.
2. Send some requests from the pod client and find the service that really causes the delay. Write its name into /work/slow.txt
3. The slow service has an environment variable DELAY_MS. Set it to 0.

Jaeger API: curl "http://<jaeger address>:16686/api/traces?service=front.trace&limit=5"
EOF
read -rd '' HINT <<'EOF'
Trong Telemetry: `tracing[].providers` và `randomSamplingPercentage`.
Service chậm thật là span dài mà các span con của nó cộng lại lại ngắn.
EOF
read -rd '' WHY <<'EOF'
Span cha luôn dài ít nhất bằng span con, nên front và orders trông cũng chậm. Phải lấy thời gian của span trừ đi thời gian của các span con.
Sidecar tạo span, nhưng app phải chuyển tiếp header trace (traceparent). Không chuyển thì trace bị đứt thành từng mảnh.
EOF
setup() {
  reset_all; lb_pool; need_istio; new_ns tracing trace; kubectl label ns trace istio-injection=enabled; rm -f /work/slow.txt
  kubectl -n istio-system get cm istio -o json | jq '.data.mesh |= (split("\n") | map(select(test("^(extensionProviders|enableTracing|- name: jaeger|  opentelemetry:|    (port|service): )")|not)) | join("\n")) | .data.mesh += "\nenableTracing: true\nextensionProviders:\n- name: jaeger\n  opentelemetry:\n    port: 4317\n    service: jaeger.tracing.svc.cluster.local\n"' | kubectl apply -f -
  apply <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata: {name: jaeger, namespace: tracing}
spec:
  selector: {matchLabels: {app: jaeger}}
  template:
    metadata: {labels: {app: jaeger}}
    spec:
      containers: [{name: jaeger, image: jaegertracing/jaeger:2.23.0, ports: [{containerPort: 16686}, {containerPort: 4317}]}]
---
apiVersion: v1
kind: Service
metadata: {name: jaeger, namespace: tracing}
spec: {type: LoadBalancer, selector: {app: jaeger}, ports: [{name: http-ui, port: 16686}, {name: grpc-otlp, port: 4317, appProtocol: grpc}]}
---
apiVersion: v1
kind: ConfigMap
metadata: {name: app, namespace: trace}
data:
  app.py: |
    import http.server, os, time, urllib.request
    CALLS = [c for c in os.environ.get("CALLS", "").split(",") if c]
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            time.sleep(int(os.environ.get("DELAY_MS", "0")) / 1000)
            h = {k: v for k, v in self.headers.items() if k.lower() in ("traceparent", "tracestate", "x-request-id")}
            out = os.environ["NAME"]
            for c in CALLS:
                out += " " + urllib.request.urlopen(urllib.request.Request("http://" + c, headers=h)).read().decode()
            self.send_response(200); self.end_headers(); self.wfile.write(out.encode())
        def log_message(self, *a): pass
    http.server.ThreadingHTTPServer(("", 8080), H).serve_forever()
Y
  local s; for s in front:orders:20 orders:stock,price:30 stock::15 price::1200; do IFS=: read -r n c d <<<"$s"; apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $n, namespace: trace}
spec:
  selector: {matchLabels: {app: $n}}
  template:
    metadata: {labels: {app: $n}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: app
        image: python:3.14-alpine
        command: [python, /app/app.py]
        env: [{name: NAME, value: $n}, {name: CALLS, value: "$c"}, {name: DELAY_MS, value: "$d"}]
        ports: [{containerPort: 8080}]
        volumeMounts: [{name: app, mountPath: /app}]
      volumes: [{name: app, configMap: {name: app}}]
---
apiVersion: v1
kind: Service
metadata: {name: $n, namespace: trace}
spec: {selector: {app: $n}, ports: [{name: http, port: 80, targetPort: 8080}]}
Y
  done
  client trace; ready tracing; ready trace
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: telemetry.istio.io/v1
kind: Telemetry
metadata:
  name: trace
  namespace: trace
spec:
  tracing:
  - providers:
    - name: jaeger
    randomSamplingPercentage: 100
EOF
sleep 5
kubectl -n trace exec deploy/client -c shell -- sh -c 'for i in 1 2 3 4 5; do curl -s http://front; echo; done'
sleep 8
J=http://$(kubectl -n tracing get service jaeger -o jsonpath='{.status.loadBalancer.ingress[0].ip}'):16686
# mỗi span phía server (kind 2): tên service và số mili giây
curl -s -G "$J/api/v3/traces" -d query.service_name=front.trace -d query.search_depth=1 \
  -d query.start_time_min=$(date -u -d '-5 min' +%FT%TZ) -d query.start_time_max=$(date -u +%FT%TZ) |
  jq -r '.result.resourceSpans[] | (.resource.attributes[] | select(.key=="service.name").value.stringValue) as $s
    | .scopeSpans[].spans[] | select(.kind==2) | "\($s) \(((.endTimeUnixNano|tonumber) - (.startTimeUnixNano|tonumber))/1e6 | round)ms"'
echo price > /work/slow.txt
kubectl -n trace set env deployment/price DELAY_MS=0
kubectl -n trace rollout status deployment price
}
jg() { curl -s -m 5 "http://$(jp '{.status.loadBalancer.ingress[0].ip}' -n tracing svc jaeger):16686/api/v3/services"; }
fast() { local t; t=$(from trace client -o /dev/null -w '%{time_total}' http://front); awk "BEGIN{exit !($t>0 && $t<0.6)}"; }
check() {
  want "Telemetry lấy mẫu 100%" is 100 jp '{.spec.tracing[0].randomSamplingPercentage}' -n trace telemetry trace
  want "Jaeger thấy cả 4 service" has 'price\.trace' jg
  want "Đúng service chậm" is price cat /work/slow.txt
  want "front trả lời nhanh hơn 0,6 giây" fast
}
