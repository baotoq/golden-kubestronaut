DOMAIN=security MINUTES=8
TITLE="Mã hóa traffic giữa các node bằng WireGuard"
DOC=https://docs.cilium.io/en/stable/security/network/encryption-wireguard/
read -rd '' TASK <<'EOF'
Cilium is installed with Helm (release cilium, namespace kube-system, version 1.20.6). Traffic between nodes is not encrypted.

1. Turn on transparent encryption with WireGuard, for pod traffic and for node traffic. Keep all other settings.
2. Write the number of WireGuard peers that one agent sees into /work/peers.txt
EOF
read -rd '' HINT <<'EOF'
Giá trị Helm: `encryption.enabled`, `encryption.type`, `encryption.nodeEncryption`. Giữ cấu hình cũ bằng `--reuse-values`.
Kiểm tra: `cilium-dbg encrypt status` trong pod cilium.
EOF
read -rd '' WHY <<'EOF'
Mỗi node là một peer, nên cụm 3 node thì mỗi agent thấy 2 peer. Cilium tự tạo và trao đổi khóa.
Pod trên cùng một node không được mã hóa vì gói không rời máy. WireGuard cần kernel có hỗ trợ.
EOF
setup() {
  if ! docker exec ckne-worker sh -c 'ip link add wgtest type wireguard && ip link del wgtest'; then echo "Kernel của máy này không có WireGuard nên không làm được bài này."; return 1; fi
  reset_all; cilium_changed; new_ns enc; web enc api; client enc; ready enc; rm -f /work/peers.txt
}
solve() {
helm upgrade cilium cilium/cilium --version 1.20.6 -n kube-system --reuse-values \
  --set encryption.enabled=true --set encryption.type=wireguard --set encryption.nodeEncryption=true
kubectl -n kube-system rollout restart daemonset cilium
kubectl -n kube-system rollout status daemonset cilium --timeout=5m
sleep 10
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg encrypt status
kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg encrypt status | awk '/Number of peers/ {print $NF}' > /work/peers.txt
}
check() {
  want "Cilium báo mã hóa WireGuard" has 'Encryption: +Wireguard' kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg status
  want "Mã hóa cả traffic của node" has 'NodeEncryption: Enabled' kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg status
  want "Cấu hình cũ vẫn còn (Gateway API)" is true sh -c 'helm -n kube-system get values cilium -o json | jq .gatewayAPI.enabled'
  want "Đúng số peer" is 2 cat /work/peers.txt
  want "App vẫn chạy" has '^api' from enc client http://api
}
