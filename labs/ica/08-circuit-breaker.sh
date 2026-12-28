DOMAIN=traffic MINUTES=8
TITLE="Circuit breaker và outlier detection"
DOC=https://istio.io/latest/docs/tasks/traffic-management/circuit-breaking/
read -rd '' TASK <<'EOF'
In the namespace shop, protect the Service httpbin (port 8000) with one DestinationRule named httpbin:

- at most 1 TCP connection
- at most 1 pending HTTP request, and at most 1 request per connection
- a pod that returns 3 consecutive 5xx errors is ejected for 2 minutes; check every 5 seconds; up to 100% of the pods can be ejected

Save the output of a command that shows how many requests were rejected by the pending-request limit (Envoy statistics of the client pod) in /work/overflow.txt.
EOF
read -rd '' HINT <<'EOF'
Giới hạn nằm ở `trafficPolicy.connectionPool` (tcp và http), loại pod lỗi ở `trafficPolicy.outlierDetection`.
Tạo tải: gọi song song nhiều curl từ pod client. Số liệu: `pilot-agent request GET stats` trong container istio-proxy, tìm `pending_overflow`.
EOF
read -rd '' WHY <<'EOF'
connectionPool chặn ngay khi quá tải và trả 503. outlierDetection thì tạm loại pod hay lỗi ra khỏi danh sách.
Istio mặc định ẩn bớt số liệu này. Pod client ở đây đã bật sẵn qua annotation `proxy.istio.io/config`.
Hai cơ chế nằm ở proxy của bên gọi. `upstream_rq_pending_overflow` tăng nghĩa là circuit breaker đang chặn.
EOF
setup() { need_istio; mesh_ns shop; bin shop; client shop
  # Istio mặc định bỏ bớt số liệu cluster của Envoy, bật lại cho pod client
  kubectl -n shop patch deploy client --type=merge -p '{"spec":{"template":{"metadata":{"annotations":{"proxy.istio.io/config":"proxyStatsMatcher:\n  inclusionPrefixes: [cluster.outbound]"}}}}}'
  kubectl -n shop rollout status deploy client; ready shop; rm -f /work/overflow.txt
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata:
  name: httpbin
  namespace: shop
spec:
  host: httpbin
  trafficPolicy:
    connectionPool:
      tcp: {maxConnections: 1}
      http: {http1MaxPendingRequests: 1, maxRequestsPerConnection: 1}
    outlierDetection:
      consecutive5xxErrors: 3
      interval: 5s
      baseEjectionTime: 2m
      maxEjectionPercent: 100
EOF
sleep 3
kubectl -n shop exec deploy/client -c curl -- sh -c 'for i in $(seq 20); do curl -s -o /dev/null -w "%{http_code}\n" http://httpbin:8000/delay/1 & done; wait'
kubectl -n shop exec deploy/client -c istio-proxy -- pilot-agent request GET stats | grep 'httpbin.*pending_overflow' > /work/overflow.txt
}
D='.spec.trafficPolicy'
dr() { jp "{$D.$1}" -n shop dr httpbin; }
rejects() { kubectl -n shop exec deploy/client -c curl -- sh -c 'for i in $(seq 20); do curl -s -o /dev/null -w "%{http_code}\n" http://httpbin:8000/delay/1 & done; wait' | grep -q 503; }
check() {
  want "Tối đa 1 kết nối TCP" is 1 dr connectionPool.tcp.maxConnections
  want "Tối đa 1 request chờ" is 1 dr connectionPool.http.http1MaxPendingRequests
  want "1 request mỗi kết nối" is 1 dr connectionPool.http.maxRequestsPerConnection
  want "Loại pod sau 3 lỗi 5xx" is 3 dr outlierDetection.consecutive5xxErrors
  want "Kiểm tra mỗi 5 giây" is 5s dr outlierDetection.interval
  want "Loại trong 2 phút" has '^(2m|2m0s|120s)$' dr outlierDetection.baseEjectionTime
  want "Loại được 100% pod" is 100 dr outlierDetection.maxEjectionPercent
  want "20 request song song: có request bị 503" rejects
  want "/work/overflow.txt có số liệu lớn hơn 0" has 'pending_overflow: *[1-9]' cat /work/overflow.txt
}
