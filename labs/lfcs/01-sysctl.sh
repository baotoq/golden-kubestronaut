DOMAIN=operations MINUTES=5 HOST=srv1
TITLE="Tham số kernel: đổi ngay và giữ lâu dài"
DOC=https://man7.org/linux/man-pages/man8/sysctl.8.html
read -rd '' TASK <<'EOF'
On srv1 (connect with: ssh srv1):

1. Turn on IPv4 forwarding, now and after every reboot. Use the file /etc/sysctl.d/60-lab.conf
2. In the same file: set vm.swappiness to 15. It must be active now.
3. Set net.core.somaxconn to 2048 only for the running system. It must not survive a reboot.
4. Write the current value of kernel.pid_max into /root/pid_max.txt (only the number).
EOF
read -rd '' HINT <<'EOF'
`sysctl -w` chỉ đổi ngay. Nạp file: `sysctl -p <file>` hoặc `sysctl --system`. Chỉ lấy số: `sysctl -n`.
EOF
read -rd '' WHY <<'EOF'
Ghi vào file mà không nạp thì chưa có tác dụng. `sysctl -w` thì ngược lại, mất khi khởi động lại. Đề thường đòi cả hai.
EOF
setup() { reset_vms; on srv1 'sysctl -qw net.ipv4.ip_forward=0 vm.swappiness=60'; }
solve() {
cat > /etc/sysctl.d/60-lab.conf <<'EOF'
net.ipv4.ip_forward = 1
vm.swappiness = 15
EOF
sysctl -p /etc/sysctl.d/60-lab.conf
sysctl -w net.core.somaxconn=2048
sysctl -n kernel.pid_max > /root/pid_max.txt
}
check() {
  s1 "IP forwarding đang bật" '[ "$(sysctl -n net.ipv4.ip_forward)" = 1 ]'
  s1 "swappiness đang là 15" '[ "$(sysctl -n vm.swappiness)" = 15 ]'
  s1 "Cả hai có trong 60-lab.conf" 'grep -Eq "^net.ipv4.ip_forward *= *1" /etc/sysctl.d/60-lab.conf && grep -Eq "^vm.swappiness *= *15" /etc/sysctl.d/60-lab.conf'
  s1 "somaxconn đang là 2048" '[ "$(sysctl -n net.core.somaxconn)" = 2048 ]'
  s1 "somaxconn không nằm trong file cấu hình" '! grep -rqs "somaxconn" /etc/sysctl.conf /etc/sysctl.d'
  s1 "Đúng pid_max" '[ "$(cat /root/pid_max.txt)" = "$(sysctl -n kernel.pid_max)" ]'
}
