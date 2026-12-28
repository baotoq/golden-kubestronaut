DOMAIN=operations MINUTES=9 HOST=srv1
TITLE="Tạo service systemd và sửa service hỏng"
DOC=https://man7.org/linux/man-pages/man5/systemd.service.5.html
read -rd '' TASK <<'EOF'
On srv1:

1. Create the service hello: it runs /usr/local/bin/hello.sh (exists) as the user nobody, starts after the network, and restarts 3 seconds after a failure. It runs now and at boot.
2. The service report fails to start. Find out why and repair it. It must run now and at boot. Do not change /usr/local/bin/report.sh
3. The service noisy must never start again, also not when another unit needs it.
EOF
read -rd '' HINT <<'EOF'
Xem lỗi: `systemctl status report`, `journalctl -u report -e`. Xem file: `systemctl cat report`.
"Không bao giờ được chạy" là `mask`, không phải `disable`.
EOF
read -rd '' WHY <<'EOF'
report hỏng vì hai chỗ: `User=` trỏ tới user không tồn tại, và thư mục làm việc không có. Sửa một chỗ rồi phải chạy lại để thấy lỗi tiếp theo.
Sửa file unit xong phải `systemctl daemon-reload`. `disable` chỉ bỏ tự chạy lúc boot, unit khác vẫn gọi được. `mask` thì chặn hẳn.
EOF
setup() {
  reset_vms; run_on srv1 <<'E'
printf '#!/bin/bash\nwhile true; do echo hello; sleep 5; done\n' >/usr/local/bin/hello.sh
printf '#!/bin/bash\n[ "$(pwd)" = /var/lib/report ] || { echo "wrong directory"; exit 1; }\ntouch report.log || exit 1\nwhile true; do date >>report.log; sleep 5; done\n' >/usr/local/bin/report.sh
chmod +x /usr/local/bin/*.sh
useradd -r -s /usr/sbin/nologin reporter
cat >/etc/systemd/system/report.service <<U
[Unit]
Description=Report writer
[Service]
User=report
WorkingDirectory=/var/lib/report
ExecStart=/usr/local/bin/report.sh
[Install]
WantedBy=multi-user.target
U
printf '[Unit]\nDescription=Noisy\n[Service]\nExecStart=/usr/bin/sleep infinity\n[Install]\nWantedBy=multi-user.target\n' >/usr/lib/systemd/system/noisy.service
systemctl daemon-reload; systemctl enable --now noisy; systemctl start report; true
E
}
solve() {
cat > /etc/systemd/system/hello.service <<'EOF'
[Unit]
Description=Hello
After=network.target

[Service]
User=nobody
ExecStart=/usr/local/bin/hello.sh
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
sed -i 's/^User=.*/User=reporter/' /etc/systemd/system/report.service
install -d -o reporter -g reporter /var/lib/report
systemctl daemon-reload
systemctl enable --now hello report
systemctl disable --now noisy
systemctl mask noisy
}
check() {
  s1 "hello đang chạy và tự bật khi boot" 'systemctl is-active -q hello && systemctl is-enabled -q hello'
  s1 "hello chạy bằng user nobody" '[ "$(systemctl show -p User --value hello)" = nobody ]'
  s1 "hello tự chạy lại sau 3 giây khi lỗi" 'systemctl show hello | grep -Eq "^Restart=(on-failure|always)" && systemctl show hello | grep -q "^RestartUSec=3s"'
  s1 "hello chạy sau network" 'systemctl show -p After --value hello | grep -q network'
  s1 "report đang chạy và tự bật khi boot" 'systemctl is-active -q report && systemctl is-enabled -q report'
  s1 "report ghi được file" 'test -s /var/lib/report/report.log'
  s1 "report không chạy bằng root" '[ "$(systemctl show -p User --value report)" != root ] && [ -n "$(systemctl show -p User --value report)" ]'
  s1 "noisy đã bị mask và đã dừng" '[ "$(systemctl is-enabled noisy)" = masked ] && ! systemctl is-active -q noisy'
}
