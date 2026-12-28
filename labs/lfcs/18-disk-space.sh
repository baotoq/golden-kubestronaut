DOMAIN=storage MINUTES=8 HOST=srv1
TITLE="Đĩa đầy và đĩa bận: tìm thủ phạm"
DOC=https://man7.org/linux/man-pages/man1/iostat.1.html
read -rd '' TASK <<'EOF'
On srv1 the filesystem /data is full, and the disk is busy.

1. Write the path of the largest file in /data into /root/largest.txt and delete this file.
2. After that, df still shows much more use than du. A process holds a deleted file. Write the name of its systemd service into /root/holder.txt and free the space without a reboot.
3. Another service writes to /data all the time. Write the name of this service into /root/writer.txt, then stop it and disable it.
4. At the end /data is less than 30% full. Do not unmount or format it.
EOF
read -rd '' HINT <<'EOF'
File lớn: `du -ax /data | sort -n | tail`. File đã xóa nhưng còn bị giữ: `lsof +L1 /data`. Ai đang ghi: `iotop -bo -n 3` hoặc `pidstat -d 2 3`.
Từ PID ra service: `systemctl status <PID>`.
EOF
read -rd '' WHY <<'EOF'
Xóa file mà tiến trình vẫn mở thì chỗ trống chưa được trả lại. Khởi động lại service đó là xong.
`df` đếm block thật của filesystem, `du` chỉ cộng các file nhìn thấy. Hai số lệch nhau là dấu hiệu của file đã xóa còn bị giữ, hoặc hết inode (`df -i`).
EOF
setup() { reset_vms; run_on srv1 <<'E'
command -v lsof >/dev/null || true
mkfs.ext4 -q /dev/vdb; mkdir -p /data; mount /dev/vdb /data; mkdir -p /data/a/b /data/cache
fallocate -l 350M /data/a/b/core.4711; fallocate -l 60M /data/cache/index.db
printf '#!/bin/bash\nfallocate -l 400M /data/cache/tmp.bin\nexec 7</data/cache/tmp.bin\nrm /data/cache/tmp.bin\nexec sleep infinity\n' >/usr/local/bin/indexer.sh
printf '#!/bin/bash\nwhile true; do dd if=/dev/urandom of=/data/cache/spool bs=64k count=80 conv=fsync status=none; sleep 0.3; done\n' >/usr/local/bin/syncer.sh
chmod +x /usr/local/bin/*.sh
for s in indexer syncer; do printf '[Service]\nExecStart=/usr/local/bin/%s.sh\n[Install]\nWantedBy=multi-user.target\n' $s >/etc/systemd/system/$s.service; done
sed -i 's/^exec 7/[ -f \/run\/indexer.done ] \&\& exec sleep infinity; touch \/run\/indexer.done\nexec 7/; ' /usr/local/bin/indexer.sh
sed -i 's/^fallocate/[ -f \/run\/indexer.done ] || fallocate/' /usr/local/bin/indexer.sh
systemctl daemon-reload; systemctl enable -q --now indexer syncer; sleep 2
E
}
solve() {
df -h /data
du -ax /data | sort -n | tail -3
echo /data/a/b/core.4711 > /root/largest.txt
rm /data/a/b/core.4711
lsof +L1 /data
PID=$(lsof -t +L1 /data | head -1)
systemctl status $PID --no-pager | head -1
echo indexer > /root/holder.txt
systemctl restart indexer
pidstat -d 2 2 || true
echo syncer > /root/writer.txt
systemctl disable --now syncer
df -h /data
}
check() {
  s1 "Đúng file lớn nhất, đã xóa" 'grep -qx /data/a/b/core.4711 /root/largest.txt && [ ! -e /data/a/b/core.4711 ]'
  s1 "Đúng service giữ file đã xóa" 'grep -Eqx "indexer(.service)?" /root/holder.txt'
  s1 "Không còn file đã xóa bị giữ" '[ -z "$(lsof -t +L1 /data 2>/dev/null)" ]'
  s1 "Đúng service đang ghi, đã tắt hẳn" 'grep -Eqx "syncer(.service)?" /root/writer.txt && ! systemctl is-active -q syncer && ! systemctl is-enabled -q syncer'
  s1 "/data còn dưới 30%" 'findmnt -n /data && [ "$(df --output=pcent /data | tail -1 | tr -dc 0-9)" -lt 30 ]'
}
