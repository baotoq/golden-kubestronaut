DOMAIN=operations MINUTES=9 HOST=srv2
TITLE="SELinux: cổng, nhãn file, boolean"
DOC=https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/9/html/using_selinux/index
read -rd '' TASK <<'EOF'
On srv2 (AlmaLinux). SELinux must stay in enforcing mode, now and after a reboot.

1. Apache (httpd) is configured to listen on port 8765 and to serve /web, but it does not start. Make it work with SELinux: allow the port and give /web and everything in it the right type. The settings must survive a relabel.
2. httpd runs now and at boot. curl http://localhost:8765 shows the page.
3. Allow httpd to connect to other network services, permanently.
EOF
read -rd '' HINT <<'EOF'
Ba lệnh: `semanage port`, `semanage fcontext` rồi `restorecon -Rv`, và `setsebool -P`. Xem bị chặn gì: `ausearch -m avc -ts recent`.
EOF
read -rd '' WHY <<'EOF'
`chcon` đổi nhãn tạm thời, relabel là mất. `semanage fcontext` ghi luật, `restorecon` áp luật đó vào file.
Boolean thiếu `-P` sẽ về như cũ sau reboot. Tắt SELinux không phải là lời giải, và đề sẽ trừ điểm.
EOF
setup() { reset_vms; run_on srv2 <<'E'
mkdir -p /web; echo "selinux ok" >/web/index.html
sed -i 's/^Listen 80$/Listen 8765/; s#^DocumentRoot .*#DocumentRoot "/web"#; s#<Directory "/var/www/html">#<Directory "/web">#' /etc/httpd/conf/httpd.conf
semanage fcontext -d "/web(/.*)?" 2>/dev/null; chcon -R -t default_t /web; systemctl start httpd; true
E
}
solve() {
semanage port -a -t http_port_t -p tcp 8765
semanage fcontext -a -t httpd_sys_content_t '/web(/.*)?'
restorecon -Rv /web
setsebool -P httpd_can_network_connect on
systemctl enable --now httpd
curl -s http://localhost:8765
}
check() {
  s2 "SELinux vẫn enforcing" '[ "$(getenforce)" = Enforcing ] && grep -q "^SELINUX=enforcing" /etc/selinux/config'
  s2 "Cổng 8765 thuộc http_port_t" 'semanage port -l | grep "^http_port_t" | grep -qw 8765'
  s2 "Có luật nhãn cho /web" 'semanage fcontext -l -C | grep "^/web" | grep -q httpd_sys_content_t'
  s2 "File đã mang nhãn đúng" 'ls -Z /web/index.html | grep -q httpd_sys_content_t'
  s2 "Boolean được lưu lâu dài" 'semanage boolean -l | grep "^httpd_can_network_connect " | grep -Eq "on *, *on"'
  s2 "httpd đang chạy và tự bật" 'systemctl is-active -q httpd && systemctl is-enabled -q httpd'
  s2 "Trang hiện đúng" 'curl -s -m 5 localhost:8765 | grep -q "selinux ok"'
}
