DOMAIN=operations MINUTES=8 HOST=srv1
TITLE="Hẹn giờ: cron, systemd timer, at"
DOC=https://man7.org/linux/man-pages/man5/crontab.5.html
read -rd '' TASK <<'EOF'
On srv1. The script /usr/local/bin/cleanup.sh exists, and so does the user alice.

1. As user alice, run /usr/local/bin/cleanup.sh every 15 minutes, Monday to Friday, with cron (their own crontab).
2. Create the systemd timer backup.timer: it starts backup.service every day at 02:30 and catches up a run that was missed while the machine was off. backup.service runs /usr/local/bin/cleanup.sh once. The timer is active now and at boot.
3. With at: create the file /root/at-done two hours from now.
EOF
read -rd '' HINT <<'EOF'
Sửa crontab của người khác: `crontab -u alice -e`. Lịch của timer: `OnCalendar=`, thử bằng `systemd-analyze calendar "*-*-* 02:30"`.
EOF
read -rd '' WHY <<'EOF'
Timer cùng tên với service thì tự gọi service đó. Bật là bật timer, không bật service. `Persistent=true` làm bù lần bị lỡ, cron thường không có.
EOF
setup() { reset_vms; run_on srv1 <<'E'
useradd -m -s /bin/bash alice; printf '#!/bin/bash\ndate >>/tmp/cleanup.log\n' >/usr/local/bin/cleanup.sh; chmod +x /usr/local/bin/cleanup.sh; systemctl enable -q --now cron atd
E
}
solve() {
echo '*/15 * * * 1-5 /usr/local/bin/cleanup.sh' | crontab -u alice -
cat > /etc/systemd/system/backup.service <<'EOF'
[Unit]
Description=Backup

[Service]
Type=oneshot
ExecStart=/usr/local/bin/cleanup.sh
EOF
cat > /etc/systemd/system/backup.timer <<'EOF'
[Unit]
Description=Daily backup

[Timer]
OnCalendar=*-*-* 02:30:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
systemctl daemon-reload
systemctl enable --now backup.timer
echo 'touch /root/at-done' | at now + 2 hours
}
check() {
  s1 "Cron của alice đúng lịch" 'crontab -u alice -l | grep -Eq "^(\*/15|0,15,30,45) +\* +\* +\* +(1-5|[Mm][Oo][Nn]-[Ff][Rr][Ii]) +/usr/local/bin/cleanup.sh"'
  s1 "backup.timer đang chạy và tự bật" 'systemctl is-active -q backup.timer && systemctl is-enabled -q backup.timer'
  s1 "Lần chạy tới là 02:30" 'systemctl show -p NextElapseUSecRealtime --value backup.timer | grep -q "02:30:00"'
  s1 "Chạy bù khi bị lỡ" 'systemctl show -p Persistent --value backup.timer | grep -q yes'
  s1 "backup.service chạy được" 'systemctl start backup.service'
  s1 "Có việc at sau khoảng 2 giờ" 'j=$(atq | head -1 | cut -f1); at -c $j | grep -q "touch /root/at-done" && t=$(date -d "$(atq | head -1 | cut -f2 | sed "s/ [a-z] .*//")" +%s) && d=$((t - $(date +%s))) && [ $d -gt 5400 ] && [ $d -le 7260 ]'
}
