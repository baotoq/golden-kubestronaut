DOMAIN=operations MINUTES=9 HOST=srv1
TITLE="Cứu filesystem hỏng và fstab sai"
DOC=https://man7.org/linux/man-pages/man8/e2fsck.8.html
read -rd '' TASK <<'EOF'
On srv1:

1. The ext4 filesystem on /dev/vdb cannot be mounted: its main superblock is damaged. Repair it without losing the files, and mount it at /data now.
2. /data must be mounted at every boot, by UUID. If the disk is missing, the boot must not stop.
3. /etc/fstab has a wrong entry that would stop the next boot. Repair or remove it. mount -a must run without errors.
EOF
read -rd '' HINT <<'EOF'
Vị trí superblock dự phòng: `mke2fs -n /dev/vdb` (chữ -n rất quan trọng, chỉ in ra chứ không ghi). Rồi `e2fsck -b <số> /dev/vdb`.
Kiểm tra fstab: `findmnt --verify`.
EOF
read -rd '' WHY <<'EOF'
ext4 giữ nhiều bản sao superblock. `e2fsck -b` dùng một bản sao để dựng lại bản chính.
Dòng fstab sai mà không có `nofail` sẽ đưa máy vào emergency mode lúc khởi động. Luôn chạy `mount -a` và `findmnt --verify` trước khi reboot.
EOF
setup() { reset_vms; run_on srv1 <<'E'
mkfs.ext4 -q -b 4096 /dev/vdb; mkdir -p /data; mount /dev/vdb /data; echo "important" >/data/keep.txt; umount /data
dd if=/dev/zero of=/dev/vdb bs=1024 seek=1 count=2 conv=notrunc status=none; sync; blockdev --flushbufs /dev/vdb
echo 'UUID=00000000-1111-2222-3333-444444444444 /archive xfs defaults 0 2' >>/etc/fstab
E
}
solve() {
mke2fs -n -b 4096 /dev/vdb
e2fsck -y -b 32768 /dev/vdb || true      # mã thoát 1 nghĩa là đã sửa xong
sed -i '/ \/archive /d' /etc/fstab
echo "UUID=$(blkid -s UUID -o value /dev/vdb) /data ext4 defaults,nofail 0 2" >> /etc/fstab
systemctl daemon-reload
mount -a
findmnt --verify
}
check() {
  s1 "/data đang được mount" 'findmnt -n /data'
  s1 "File cũ còn nguyên" 'grep -q important /data/keep.txt'
  s1 "fstab dùng UUID và có nofail" 'grep -E "^UUID=.* /data +ext4 .*nofail" /etc/fstab'
  s1 "UUID đúng với đĩa" 'grep -q "$(blkid -s UUID -o value /dev/vdb)" /etc/fstab'
  s1 "mount -a không lỗi" 'mount -a'
}
