DOMAIN=networking MINUTES=8 HOST=srv1
TITLE="IP tĩnh, tên máy và static route"
DOC=https://netplan.readthedocs.io/en/stable/
read -rd '' TASK <<'EOF'
On srv1 (Ubuntu, netplan). srv2 is at 192.168.50.20 and has the network 10.77.0.0/24 behind it. All settings must be active now and survive a reboot. Do not touch mgmt0.

1. Add the second address 192.168.50.11/24 and the IPv6 address fd00:50::10/64 to the interface lan0. The existing address stays.
2. Add a static route to 10.77.0.0/24 through 192.168.50.20. ping 10.77.0.1 must work.
3. The name db.lab.local resolves to 192.168.50.20 on srv1, without a DNS server.
4. Write the IP address that srv1 uses as source to reach 10.77.0.1 into /root/source.txt
EOF
read -rd '' HINT <<'EOF'
Tạo file mới trong /etc/netplan, ví dụ 60-lab.yaml. Netplan gộp các file lại. Áp dụng: `netplan apply`. Xem đường đi: `ip route get`.
EOF
read -rd '' WHY <<'EOF'
`ip addr add` và `ip route add` mất sau reboot. Phải ghi vào netplan (Ubuntu) hoặc nmcli (họ Red Hat).
`ip route get` là cách nhanh nhất để biết gói sẽ đi card nào, IP nguồn nào.
EOF
setup() { reset_vms; on srv2 'ip link add lab0 type dummy; ip addr add 10.77.0.1/24 dev lab0; ip link set lab0 up'; }
solve() {
cat > /etc/netplan/60-lab.yaml <<'EOF'
network:
  version: 2
  ethernets:
    lan0:
      addresses:
      - 192.168.50.11/24
      - fd00:50::10/64
      routes:
      - to: 10.77.0.0/24
        via: 192.168.50.20
EOF
chmod 600 /etc/netplan/60-lab.yaml
netplan apply
sleep 3
echo '192.168.50.20 db.lab.local' >> /etc/hosts
ping -c 2 10.77.0.1
ip route get 10.77.0.1 | grep -oP 'src \K\S+' > /root/source.txt
}
check() {
  s1 "lan0 có đủ 2 địa chỉ IPv4" 'ip -4 addr show lan0 | grep -q "192.168.50.10/24" && ip -4 addr show lan0 | grep -q "192.168.50.11/24"'
  s1 "lan0 có địa chỉ IPv6" 'ip -6 addr show lan0 | grep -q "fd00:50::10/64"'
  s1 "Route tới 10.77.0.0/24" 'ip route show 10.77.0.0/24 | grep -q "via 192.168.50.20"'
  s1 "ping được 10.77.0.1" 'ping -c 1 -W 3 10.77.0.1'
  s1 "Đã ghi vào netplan" 'netplan get | grep -q "10.77.0.0/24" && netplan get | grep -q "192.168.50.11/24"'
  s1 "db.lab.local ra 192.168.50.20" 'getent hosts db.lab.local | grep -q "^192.168.50.20"'
  s1 "Đúng IP nguồn" '[ "$(cat /root/source.txt)" = "$(ip route get 10.77.0.1 | grep -oP "src \K\S+")" ]'
}
