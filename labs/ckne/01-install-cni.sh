DOMAIN=core MINUTES=10
TITLE="Cài CNI cho cụm mới, thay kube-proxy"
DOC=https://docs.cilium.io/en/stable/network/kubernetes/kubeproxy-free/
read -rd '' TASK <<'EOF'
kubectl now points to the new cluster cni. It has no CNI plugin and no kube-proxy, so its nodes are NotReady.
The Helm repository cilium is configured. The API server is at cni-control-plane, port 6443.

Install Cilium 1.20.6 with Helm (release cilium, namespace kube-system):
1. Cilium replaces kube-proxy.
2. Pods get addresses from 10.50.0.0/16, and every node gets a /25 block.
3. One replica of the operator.

At the end both nodes are Ready, and the Service web in the namespace demo answers from the pod client.
EOF
read -rd '' HINT <<'EOF'
Xem tên giá trị: `helm show values cilium/cilium --version 1.20.6 | less`, tìm `kubeProxyReplacement`, `k8sServiceHost`, `clusterPoolIPv4`.
EOF
read -rd '' WHY <<'EOF'
Không có kube-proxy thì ClusterIP của API server chưa chạy, nên phải chỉ thẳng `k8sServiceHost` và `k8sServicePort`. Thiếu hai giá trị này Cilium không khởi động được.
Cilium mặc định tự chia CIDR cho node (IPAM cluster-pool), không dùng podCIDR của Kubernetes. Kích thước khối đặt bằng `clusterPoolIPv4MaskSize`.
EOF
setup() {
  kind delete cluster --name cni; kind_up cni "$root/env/kind-cni.yaml"
  helm repo add cilium https://helm.cilium.io --force-update
  kubectl create ns demo; web demo web; client demo
}
solve() {
helm install cilium cilium/cilium --version 1.20.6 -n kube-system \
  --set kubeProxyReplacement=true \
  --set k8sServiceHost=cni-control-plane --set k8sServicePort=6443 \
  --set ipam.operator.clusterPoolIPv4PodCIDRList='{10.50.0.0/16}' \
  --set ipam.operator.clusterPoolIPv4MaskSize=25 \
  --set operator.replicas=1
kubectl -n kube-system rollout status daemonset cilium --timeout=5m
kubectl wait --for=condition=Ready node --all --timeout=2m
kubectl -n demo rollout status deployment web client --timeout=3m
}
check() {
  want "2 node đều Ready" is "True True" jp '{.items[*].status.conditions[?(@.type=="Ready")].status}' node
  want "Cilium thay kube-proxy" has 'KubeProxyReplacement: +True' kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg status
  want "Mỗi node có khối /25 trong 10.50.0.0/16" has '^10\.50\.[0-9.]+/25 10\.50\.[0-9.]+/25$' jp '{.items[*].spec.ipam.podCIDRs[0]}' ciliumnode
  want "Operator có 1 bản" is 1 jp '{.spec.replicas}' -n kube-system deploy cilium-operator
  want "client gọi được Service web" has '^web' from demo client http://web
}
