DOMAIN=core MINUTES=10
TITLE="Đọc IPAM, tìm chủ của IP, bắt gói"
DOC=https://docs.cilium.io/en/stable/network/concepts/ipam/cluster-pool/
read -rd '' TASK <<'EOF'
1. Write the pod CIDR that Cilium gave to each node into /work/cidrs.txt, one line per node: <node> <cidr>
2. The file /work/ip.txt has a pod IP. Write <namespace>/<pod> of its owner into /work/owner.txt
3. The pod client in the namespace net calls the Service api every second, but some calls go to a wrong port. Capture traffic in the network namespace of the pod client and write the wrong TCP destination port into /work/port.txt
EOF
read -rd '' HINT <<'EOF'
CIDR nằm trong object `ciliumnode`, không phải trong `node.spec.podCIDR`.
Pod client có sẵn tcpdump. Lọc gói mở kết nối: `tcpdump -nn -i eth0 'tcp[tcpflags] & tcp-syn != 0'`
EOF
read -rd '' WHY <<'EOF'
Cilium tự quản IP (cluster-pool) nên `spec.podCIDR` của node có thể khác với dải pod dùng thật. Luôn xem CiliumNode.
Gói SYN lặp lại mà không có SYN-ACK nghĩa là không ai trả lời. Pod không có tcpdump thì gắn thêm: `kubectl debug -it <pod> --image=nicolaka/netshoot --target=<container>`.
EOF
setup() {
  reset_all; new_ns net other; web net api 2; web other blog 3; client net; ready net; ready other
  rm -f /work/cidrs.txt /work/owner.txt /work/port.txt
  jp '{.items[1].status.podIP}' -n other pod >/work/ip.txt
  kubectl -n net patch deploy client --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/command","value":["sh","-c","while true; do curl -s -m 1 -o /dev/null http://api; curl -s -m 1 -o /dev/null http://$(dig +short api.net.svc.cluster.local):8181; sleep 1; done"]}]'
  kubectl -n net rollout status deploy client
}
solve() {
kubectl get ciliumnode -o jsonpath='{range .items[*]}{.metadata.name} {.spec.ipam.podCIDRs[0]}{"\n"}{end}' > /work/cidrs.txt
kubectl get pods -A -o wide | grep -w "$(cat /work/ip.txt)" | awk '{print $1"/"$2}' > /work/owner.txt
kubectl -n net exec deploy/client -- timeout 6 tcpdump -nn -i eth0 'tcp[tcpflags] & tcp-syn != 0' || true
echo 8181 > /work/port.txt
}
cidrs_ok() { [ "$(sort /work/cidrs.txt)" = "$(jp '{range .items[*]}{.metadata.name} {.spec.ipam.podCIDRs[0]}{"\n"}{end}' ciliumnode | sort)" ]; }
check() {
  local ip; ip=$(cat /work/ip.txt)
  want "Đúng CIDR của từng node" cidrs_ok
  want "Đúng pod đang giữ $ip" is "$(jp "{range .items[?(@.status.podIP==\"$ip\")]}{.metadata.namespace}/{.metadata.name}{end}" pod -A)" cat /work/owner.txt
  want "Đúng cổng sai" is 8181 cat /work/port.txt
}
