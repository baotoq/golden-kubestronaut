DOMAIN=traffic MINUTES=9
TITLE="Ưu tiên cùng zone, hỏng thì chuyển zone"
DOC=https://istio.io/latest/docs/tasks/traffic-management/locality-load-balancing/failover/
read -rd '' TASK <<'EOF'
The Service cart in the namespace shop runs in two zones: version a in zone-a and version b in zone-b (region vn). The pod client runs in zone-a. Today it gets answers from both zones.

1. Create the DestinationRule cart so that client gets answers only from its own zone while the pods there are healthy. When they are not healthy, traffic must move to the other zone.
2. Eject a pod after 1 consecutive 5xx error, for 1 minute, with a check every 1 second.
3. Prove it: scale cart-a to 0, call cart from client, and save the answer in /work/failover.txt. Then scale cart-a back to 1.
EOF
read -rd '' HINT <<'EOF'
`trafficPolicy.loadBalancer.localityLbSetting.enabled: true`, và bắt buộc phải có `outlierDetection`.
Istio lấy zone từ nhãn `topology.kubernetes.io/zone` của node.
EOF
read -rd '' WHY <<'EOF'
Không có outlierDetection thì Envoy không biết pod nào hỏng, nên ưu tiên theo zone không hoạt động.
Trong cùng region, Istio tự ưu tiên cùng zone trước. Phần `failover` chỉ dùng để chỉ định chuyển giữa các region.
EOF
setup() {
  need_istio; mesh_ns shop; web shop cart a; web shop cart b; client shop; rm -f /work/failover.txt
  local p; for p in cart-a:zone-a cart-b:zone-b client:zone-a; do
    kubectl -n shop patch deploy "${p%:*}" -p "{\"spec\":{\"template\":{\"spec\":{\"nodeSelector\":{\"topology.kubernetes.io/zone\":\"${p#*:}\"}}}}}"
  done
  kubectl -n shop rollout status deploy --timeout=120s
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata:
  name: cart
  namespace: shop
spec:
  host: cart.shop.svc.cluster.local
  trafficPolicy:
    loadBalancer:
      simple: ROUND_ROBIN
      localityLbSetting:
        enabled: true
    outlierDetection:
      consecutive5xxErrors: 1
      interval: 1s
      baseEjectionTime: 1m
EOF
kubectl -n shop scale deployment cart-a --replicas=0
kubectl -n shop wait --for=delete pod -l app=cart,version=a --timeout=60s
sleep 3
kubectl -n shop exec deploy/client -c curl -- curl -s http://cart > /work/failover.txt
kubectl -n shop scale deployment cart-a --replicas=1
kubectl -n shop rollout status deployment cart-a
}
near() { local o; o=$(many 20 from shop client http://cart); grep -q 'cart a' <<<"$o" && ! grep -q 'cart b' <<<"$o"; }
check() {
  want "Có localityLbSetting" is true jp '{.spec.trafficPolicy.loadBalancer.localityLbSetting.enabled}' -n shop dr cart
  want "outlierDetection đúng 1 lỗi, 1s" is "1 1s" jp '{.spec.trafficPolicy.outlierDetection.consecutive5xxErrors} {.spec.trafficPolicy.outlierDetection.interval}' -n shop dr cart
  want "Bình thường: 20 lần đều từ zone-a" near
  want "Lúc zone-a hỏng, zone-b trả lời" has 'cart b' cat /work/failover.txt
}
