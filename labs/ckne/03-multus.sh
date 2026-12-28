DOMAIN=core MINUTES=10
TITLE="Pod có hai card mạng với Multus"
DOC=https://github.com/k8snetworkplumbingwg/multus-cni/blob/master/docs/quickstart.md
read -rd '' TASK <<'EOF'
Multus is installed. The CNI plugins bridge, macvlan and static are on every node.
In the namespace dual:

1. Create the NetworkAttachmentDefinition storage: CNI type macvlan, master eth0, mode bridge, addresses with the static IPAM plugin (the address comes from the pod).
2. Create the pods left (192.168.77.10/24) and right (192.168.77.11/24), image nicolaka/netshoot:v0.17, command sleep infinity. Each has a second interface named net-storage on the network storage.
3. The first interface must stay the normal cluster network.
4. left can ping right over net-storage.
EOF
read -rd '' HINT <<'EOF'
Annotation `k8s.v1.cni.cncf.io/networks` nhận JSON: `[{"name":"storage","interface":"net-storage","ips":["192.168.77.10/24"]}]`.
Muốn IPAM static nhận IP từ pod thì cấu hình cần `"capabilities": {"ips": true}`.
EOF
read -rd '' WHY <<'EOF'
Multus gọi CNI chính trước để tạo eth0, rồi gọi thêm từng mạng trong annotation. Service, DNS và probe vẫn chạy qua eth0.
`capabilities.ips` cho phép truyền IP từ annotation vào plugin. Thiếu nó plugin static báo lỗi và pod kẹt ở ContainerCreating.
EOF
setup() {
  reset_all
  local n a; a=$(dpkg --print-architecture); mkdir -p /tmp/cni
  [ -f /tmp/cni/macvlan ] || curl -fsSL https://github.com/containernetworking/plugins/releases/download/v1.10.0/cni-plugins-linux-$a-v1.10.0.tgz | tar xz -C /tmp/cni
  for n in $(kind get nodes --name ckne); do for p in bridge macvlan static; do docker cp -q /tmp/cni/$p "$n:/opt/cni/bin/$p"; done; done
  kubectl apply -f https://raw.githubusercontent.com/k8snetworkplumbingwg/multus-cni/v4.3.2/deployments/multus-daemonset-thick.yml
  kubectl -n kube-system set resources ds/kube-multus-ds --limits=memory=200Mi --requests=memory=50Mi,cpu=20m
  kubectl -n kube-system rollout status ds/kube-multus-ds --timeout=200s
  new_ns dual
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: k8s.cni.cncf.io/v1
kind: NetworkAttachmentDefinition
metadata:
  name: storage
  namespace: dual
spec:
  config: |
    {
      "cniVersion": "0.3.1",
      "name": "storage",
      "type": "macvlan",
      "master": "eth0",
      "mode": "bridge",
      "capabilities": {"ips": true},
      "ipam": {"type": "static"}
    }
---
apiVersion: v1
kind: Pod
metadata:
  name: left
  namespace: dual
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name":"storage","interface":"net-storage","ips":["192.168.77.10/24"]}]'
spec:
  containers:
  - name: shell
    image: nicolaka/netshoot:v0.17
    command: ["sleep", "infinity"]
---
apiVersion: v1
kind: Pod
metadata:
  name: right
  namespace: dual
  annotations:
    k8s.v1.cni.cncf.io/networks: '[{"name":"storage","interface":"net-storage","ips":["192.168.77.11/24"]}]'
spec:
  containers:
  - name: shell
    image: nicolaka/netshoot:v0.17
    command: ["sleep", "infinity"]
EOF
kubectl -n dual wait --for=condition=Ready pod/left pod/right --timeout=90s
kubectl -n dual exec left -- ping -c 2 -I net-storage 192.168.77.11
}
check() {
  want "Có mạng storage kiểu macvlan" has macvlan jp '{.spec.config}' -n dual net-attach-def storage
  want "left có net-storage 192.168.77.10" has '192\.168\.77\.10/24' kubectl -n dual exec left -- ip -4 addr show net-storage
  want "right có net-storage 192.168.77.11" has '192\.168\.77\.11/24' kubectl -n dual exec right -- ip -4 addr show net-storage
  want "eth0 vẫn là mạng của cụm" has 'inet 10\.10\.' kubectl -n dual exec left -- ip -4 addr show eth0
  want "left ping được right qua net-storage" kubectl -n dual exec left -- ping -c 1 -W 2 -I net-storage 192.168.77.11
}
