DOMAIN=traffic MINUTES=8
TITLE="Egress gateway: ra ngoài bằng một IP cố định"
DOC=https://docs.cilium.io/en/stable/network/egress-gateway/egress-gateway/
read -rd '' TASK <<'EOF'
A partner server runs outside the cluster (container gk-outside, IP in /work/outside-ip). The partner accepts only one source IP: the IP of the node ckne-worker2.

1. Traffic from the pods app=billing in the namespace finance to the partner must leave the cluster through ckne-worker2. Use the label egress=yes for this node and name the policy billing.
2. All other pods and all other destinations stay as they are.

The server logs the source address: docker logs gk-outside
EOF
read -rd '' HINT <<'EOF'
Object: `CiliumEgressGatewayPolicy`, không có namespace. Chọn namespace bằng nhãn `io.kubernetes.pod.namespace` trong podSelector.
EOF
read -rd '' WHY <<'EOF'
Bình thường gói ra ngoài mang IP của node đang chạy pod, nên pod dời node là IP đổi và firewall của đối tác chặn.
Policy này là loại toàn cụm. Quên nhãn namespace thì mọi pod `app=billing` ở namespace khác cũng bị áp.
EOF
setup() {
  reset_all; outside >/work/outside-ip; new_ns finance; client finance billing; client finance other
  kubectl -n finance patch deploy billing other -p '{"spec":{"template":{"spec":{"nodeName":"ckne-worker"}}}}'
  kubectl -n finance rollout status deploy --timeout=90s; sleep 3
}
solve() {
kubectl label node ckne-worker2 egress=yes
kubectl apply -f - <<EOF
apiVersion: cilium.io/v2
kind: CiliumEgressGatewayPolicy
metadata:
  name: billing
spec:
  selectors:
  - podSelector:
      matchLabels:
        app: billing
        io.kubernetes.pod.namespace: finance
  destinationCIDRs:
  - $(cat /work/outside-ip)/32
  egressGateway:
    nodeSelector:
      matchLabels: {egress: "yes"}
EOF
}
nip() { jp '{.status.addresses[?(@.type=="InternalIP")].address}' node "$1"; }
seen() { local t="x$RANDOM$RANDOM"; from finance "$1" "http://$(cat /work/outside-ip)/$t" >/dev/null; sleep 1; docker logs gk-outside 2>&1 | grep "$t" | grep -q "$(nip "$2")"; }
check() {
  want "Có policy billing" kubectl get ciliumegressgatewaypolicy billing
  want "billing ra ngoài bằng IP của ckne-worker2" seen billing ckne-worker2
  want "Pod khác vẫn ra bằng IP của ckne-worker" seen other ckne-worker
}
