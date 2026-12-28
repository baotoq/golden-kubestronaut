DOMAIN=networking MINUTES=8 HOST=srv1
TITLE="Bond và bridge"
DOC=https://netplan.readthedocs.io/en/stable/netplan-yaml/
read -rd '' TASK <<'EOF'
On srv1 the interfaces spare1 and spare2 are free. Active now and after a reboot:

1. Combine them into the bond bond0: mode active-backup, link check every 100 ms, spare1 is the preferred interface.
2. Create the bridge br0 with bond0 as its port, without spanning tree. br0 has the address 172.20.0.1/24.
3. Write the name of the currently active interface of the bond into /root/active.txt
EOF
read -rd '' HINT <<'EOF'
netplan: khối `bonds` (parameters: mode, mii-monitor-interval, primary) và `bridges` (interfaces, parameters: stp). Xem bond: `/proc/net/bonding/bond0`.
EOF
read -rd '' WHY <<'EOF'
IP đặt ở lớp trên cùng (br0), không đặt ở bond hay card thật. active-backup chỉ dùng một card mỗi lúc nên không cần cấu hình switch, khác với 802.3ad.
EOF
setup() { reset_vms; }
solve() {
cat > /etc/netplan/70-bond.yaml <<'EOF'
network:
  version: 2
  ethernets:
    spare1: {}
    spare2: {}
  bonds:
    bond0:
      interfaces: [spare1, spare2]
      parameters:
        mode: active-backup
        mii-monitor-interval: 100
        primary: spare1
  bridges:
    br0:
      interfaces: [bond0]
      addresses: [172.20.0.1/24]
      parameters:
        stp: false
EOF
chmod 600 /etc/netplan/70-bond.yaml
netplan apply
sleep 5
cat /sys/class/net/bond0/bonding/active_slave > /root/active.txt
}
check() {
  s1 "bond0 kiểu active-backup" 'grep -q active-backup /sys/class/net/bond0/bonding/mode'
  s1 "Có đủ 2 card trong bond0" 'grep -q spare1 /sys/class/net/bond0/bonding/slaves && grep -q spare2 /sys/class/net/bond0/bonding/slaves'
  s1 "Kiểm tra link mỗi 100 ms, ưu tiên spare1" '[ "$(cat /sys/class/net/bond0/bonding/miimon)" = 100 ] && grep -q spare1 /sys/class/net/bond0/bonding/primary'
  s1 "bond0 nằm trong br0" 'ls /sys/class/net/br0/brif | grep -q bond0'
  s1 "br0 có 172.20.0.1/24, không STP" 'ip -4 addr show br0 | grep -q 172.20.0.1/24 && [ "$(cat /sys/class/net/br0/bridge/stp_state)" = 0 ]'
  s1 "Đã ghi vào netplan" 'netplan get | grep -q bond0 && netplan get | grep -q br0'
  s1 "Đúng card đang hoạt động" '[ "$(cat /root/active.txt)" = "$(cat /sys/class/net/bond0/bonding/active_slave)" ]'
}
