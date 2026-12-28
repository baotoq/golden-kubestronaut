DOMAIN=networking MINUTES=10 HOST=srv1
TITLE="nftables: lọc gói, chuyển cổng, NAT"
DOC=https://wiki.nftables.org/wiki-nftables/index.php/Main_Page
read -rd '' TASK <<'EOF'
On srv1, write the firewall in /etc/nftables.conf (nftables service, active now and at boot). mgmt0 must stay fully open, otherwise you lose the connection.

1. Incoming on lan0: allow replies to existing connections, ICMP, and TCP ports 22 and 8000. Drop everything else.
2. Port redirection: connections to lan0, TCP port 80, go to the local port 8000 (a web server runs there).
3. srv1 is the router for the network 10.88.0.0/24: packets from it that leave through mgmt0 get the address of mgmt0 (masquerade). IP forwarding is on, also after a reboot.

Test from srv2: curl http://192.168.50.10
EOF
read -rd '' HINT <<'EOF'
Ba chain: `input` (filter), `prerouting` (nat, `redirect to :8000`), `postrouting` (nat, `masquerade`).
Thử cú pháp trước: `nft -c -f /etc/nftables.conf`.
EOF
read -rd '' WHY <<'EOF'
Redirect xảy ra ở prerouting, trước chain input. Vì vậy input thấy cổng 8000 chứ không thấy cổng 80, và phải mở 8000.
Quên luật `ct state established,related` thì máy gửi đi được mà không nhận được trả lời.
EOF
setup() { reset_vms; run_on srv1 <<'E'
sysctl -qw net.ipv4.ip_forward=0; mkdir -p /srv/w; echo "port 8000 ok" >/srv/w/index.html
printf '[Service]\nWorkingDirectory=/srv/w\nExecStart=/usr/bin/python3 -m http.server 8000\n' >/etc/systemd/system/w.service
printf '[Service]\nWorkingDirectory=/srv/w\nExecStart=/usr/bin/python3 -m http.server 9000\n' >/etc/systemd/system/w9.service
systemctl daemon-reload; systemctl start w w9
E
}
solve() {
cat > /etc/nftables.conf <<'EOF'
#!/usr/sbin/nft -f
flush ruleset
table inet lab {
  chain input {
    type filter hook input priority filter; policy drop;
    iif lo accept
    iifname "mgmt0" accept
    ct state established,related accept
    meta l4proto { icmp, ipv6-icmp } accept
    iifname "lan0" tcp dport { 22, 8000 } accept
  }
  chain prerouting {
    type nat hook prerouting priority dstnat;
    iifname "lan0" tcp dport 80 redirect to :8000
  }
  chain postrouting {
    type nat hook postrouting priority srcnat;
    ip saddr 10.88.0.0/24 oifname "mgmt0" masquerade
  }
}
EOF
nft -c -f /etc/nftables.conf
systemctl enable --now nftables
systemctl reload nftables
echo 'net.ipv4.ip_forward = 1' > /etc/sysctl.d/60-router.conf
sysctl -p /etc/sysctl.d/60-router.conf
}
check() {
  s2 "Cổng 80 được chuyển sang 8000" 'curl -s -m 4 http://192.168.50.10 | grep -q "port 8000 ok"'
  s2 "Cổng 8000 mở" 'curl -s -m 4 http://192.168.50.10:8000 | grep -q ok'
  s2 "Cổng 9000 bị chặn" '! curl -s -m 2 http://192.168.50.10:9000'
  s2 "ping được" 'ping -c 1 -W 2 192.168.50.10'
  s2 "SSH vẫn mở" 'timeout 5 bash -c "head -c 3 </dev/tcp/192.168.50.10/22" | grep -q SSH'
  s1 "srv1 vẫn gọi ra được (nhận trả lời)" 'ping -c 1 -W 2 192.168.50.20 && timeout 5 bash -c "head -c 3 </dev/tcp/192.168.50.20/22" | grep -q SSH'
  s1 "Có masquerade cho 10.88.0.0/24" 'nft list ruleset | grep "10.88.0.0/24" | grep -q masquerade'
  s1 "IP forwarding bật lâu dài" '[ "$(sysctl -n net.ipv4.ip_forward)" = 1 ] && grep -rEqs "^net.ipv4.ip_forward *= *1" /etc/sysctl.d /etc/sysctl.conf'
  s1 "nftables tự bật khi boot" 'systemctl is-enabled -q nftables && nft -c -f /etc/nftables.conf'
}
