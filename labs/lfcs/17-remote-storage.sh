DOMAIN=storage MINUTES=10 HOST=srv1
TITLE="NFS, autofs và ổ đĩa qua mạng (NBD)"
DOC=https://man7.org/linux/man-pages/man5/nfs.5.html
read -rd '' TASK <<'EOF'
srv2 (192.168.50.20) shares /exports/docs (read-write) and /exports/home (read-write) over NFS. A network block device named disk1 is offered at 10.0.2.2, port 10809. On srv1:

1. Mount /exports/docs at /docs, now and at boot. The boot must not wait for ever when srv2 is off.
2. With autofs: /auto/<name> mounts /exports/home/<name> from srv2 on demand. ls /auto/alice must work. autofs runs now and at boot. Unused mounts go away after 60 seconds.
3. Connect the block device disk1 as /dev/nbd0. It has a filesystem already. Mount it read-only at /mnt/disk1 (now is enough).
EOF
read -rd '' HINT <<'EOF'
Xem share: `showmount -e srv2`. fstab cho NFS: `_netdev,nofail`. autofs: /etc/auto.master.d/*.autofs và map dùng ký tự `*` và `&`.
NBD: `modprobe nbd`, `nbd-client <host> <port> /dev/nbd0 -N disk1`.
EOF
read -rd '' WHY <<'EOF'
`_netdev` báo systemd đợi có mạng rồi mới mount. autofs chỉ mount khi có người dùng tới, hợp với thư mục home của nhiều người.
NFS chia sẻ file. NBD và iSCSI chia sẻ cả ổ đĩa thô, máy khách tự lo filesystem, nên không mount ghi từ hai máy cùng lúc.
EOF
setup() {
  reset_vms; run_on srv2 <<'E'
mkdir -p /exports/docs /exports/home/alice /exports/home/bob; echo docs-ok >/exports/docs/readme; echo alice-ok >/exports/home/alice/file
printf '/exports/docs 192.168.50.0/24(rw,sync,no_root_squash)\n/exports/home 192.168.50.0/24(rw,sync,no_root_squash)\n' >/etc/exports
systemctl start nfs-server; exportfs -ra
E
  rm -f /tmp/nbd.img; truncate -s 64M /tmp/nbd.img; mkdir -p /tmp/nbdroot; echo nbd-ok >/tmp/nbdroot/hello; mke2fs -q -t ext4 -d /tmp/nbdroot /tmp/nbd.img
  qemu-nbd -f raw -t -r -x disk1 -p 10809 --fork -e 5 /tmp/nbd.img; on srv1 'rm -f /etc/auto.master.d/*'
}
solve() {
showmount -e 192.168.50.20
mkdir -p /docs /mnt/disk1
echo '192.168.50.20:/exports/docs /docs nfs defaults,_netdev,nofail 0 0' >> /etc/fstab
systemctl daemon-reload
mount /docs
echo '/auto /etc/auto.homes --timeout=60' > /etc/auto.master.d/homes.autofs
echo '* -fstype=nfs,rw 192.168.50.20:/exports/home/&' > /etc/auto.homes
systemctl enable autofs
systemctl restart autofs
ls /auto/alice
modprobe nbd; udevadm settle
nbd-client 10.0.2.2 10809 /dev/nbd0 -N disk1
mount -o ro /dev/nbd0 /mnt/disk1
}
check() {
  s1 "/docs mount từ srv2" 'grep -q docs-ok /docs/readme && [ "$(findmnt -no FSTYPE /docs)" = nfs4 -o "$(findmnt -no FSTYPE /docs)" = nfs ]'
  s1 "fstab có _netdev hoặc nofail" 'grep -E "^192.168.50.20:/exports/docs|^srv2:/exports/docs" /etc/fstab | grep -Eq "_netdev|nofail|x-systemd"'
  s1 "/auto/alice tự mount" 'grep -q alice-ok /auto/alice/file'
  s1 "/auto/bob cũng chạy (không khai từng tên)" 'ls -d /auto/bob/'
  s1 "Tự gỡ sau 60 giây" 'findmnt -no OPTIONS /auto | grep -q "timeout=60"'
  s1 "autofs tự bật khi boot" 'systemctl is-enabled -q autofs'
  s1 "Ổ đĩa mạng mount chỉ đọc" 'grep -q nbd-ok /mnt/disk1/hello && findmnt -no SOURCE,OPTIONS /mnt/disk1 | grep -Eq "nbd0 +ro"'
}
