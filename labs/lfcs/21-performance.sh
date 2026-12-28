DOMAIN=essential MINUTES=8 HOST=srv1
TITLE="Máy chậm: tìm tiến trình và đặt giới hạn"
DOC=https://man7.org/linux/man-pages/man5/systemd.resource-control.5.html
read -rd '' TASK <<'EOF'
srv1 is slow.

1. Find the service that uses the most CPU. Write its name into /root/cpu.txt. It must keep running, but use at most 20% of one CPU, also after a reboot.
2. The service cachefill uses more and more memory. Limit it to 200 MB (hard limit), also after a reboot. When it is killed, it must start again.
3. A process of the user root listens on TCP port 7777 and nobody knows why. Write the full path of its program into /root/listener.txt and stop it. It must not come back.
EOF
read -rd '' HINT <<'EOF'
`systemd-cgtop`, `top`, `ss -ltnp`. Đường dẫn thật của tiến trình: `readlink /proc/<PID>/exe`.
Giới hạn: `systemctl set-property <service> CPUQuota=20%`, hoặc `systemctl edit`.
EOF
read -rd '' WHY <<'EOF'
`systemctl set-property` có hiệu lực ngay và được lưu lại. Thêm `--runtime` thì chỉ giữ tới lần reboot sau.
`MemoryMax` là giới hạn cứng, quá là bị OOM kill. `MemoryHigh` chỉ làm chậm lại. Muốn tự chạy lại thì cần `Restart=`.
EOF
setup() { reset_vms; run_on srv1 <<'E'
printf '#!/bin/bash\nwhile :; do :; done\n' >/usr/local/bin/mathd; printf '#!/usr/bin/python3\nimport time\na=[]\nwhile True:\n    a.append(bytearray(4*1024*1024)); time.sleep(1.5)\n    if len(a)>80: a=[]\n' >/usr/local/bin/cachefill
cp /usr/bin/nc.openbsd /usr/local/sbin/kworkerd; chmod +x /usr/local/bin/mathd /usr/local/bin/cachefill
printf '[Service]\nExecStart=/usr/local/bin/mathd\n[Install]\nWantedBy=multi-user.target\n' >/etc/systemd/system/mathd.service
printf '[Service]\nExecStart=/usr/local/bin/cachefill\n[Install]\nWantedBy=multi-user.target\n' >/etc/systemd/system/cachefill.service
printf '[Service]\nExecStart=/usr/local/sbin/kworkerd -lk 7777\nRestart=always\nRestartSec=1\n[Install]\nWantedBy=multi-user.target\n' >/etc/systemd/system/net-helper.service
systemctl daemon-reload; systemctl enable -q --now mathd cachefill net-helper; sleep 1
E
}
solve() {
ps -eo pid,pcpu,unit,comm --sort=-pcpu | head -5
echo mathd > /root/cpu.txt
systemctl set-property mathd CPUQuota=20%
systemctl set-property cachefill MemoryMax=200M
mkdir -p /etc/systemd/system/cachefill.service.d
printf '[Service]\nRestart=always\n' > /etc/systemd/system/cachefill.service.d/restart.conf
systemctl daemon-reload
PID=$(ss -ltnpH 'sport = :7777' | grep -oP 'pid=\K[0-9]+' | head -1)
readlink /proc/$PID/exe > /root/listener.txt
systemctl status $PID --no-pager | head -1
systemctl disable --now net-helper
}
check() {
  s1 "Đúng service ngốn CPU, vẫn đang chạy" 'grep -Eqx "mathd(.service)?" /root/cpu.txt && systemctl is-active -q mathd'
  s1 "mathd bị giới hạn 20% CPU" '[ "$(systemctl show -p CPUQuotaPerSecUSec --value mathd)" = 200ms ]'
  s1 "cachefill tối đa 200 MB" 'm=$(systemctl show -p MemoryMax --value cachefill); [ "$m" = 209715200 -o "$m" = 200000000 ]'
  s1 "cachefill tự chạy lại" 'systemctl show -p Restart --value cachefill | grep -Eq "always|on-failure"'
  s1 "Giới hạn được lưu lâu dài" 'grep -rqs CPUQuota /etc/systemd/system.control /etc/systemd/system && grep -rqs MemoryMax /etc/systemd/system.control /etc/systemd/system'
  s1 "Đúng chương trình nghe cổng 7777" 'grep -qx /usr/local/sbin/kworkerd /root/listener.txt'
  s1 "Cổng 7777 đã đóng và không mở lại" 'sleep 2; ! ss -ltnH "sport = :7777" | grep -q . && ! systemctl is-enabled -q net-helper'
}
