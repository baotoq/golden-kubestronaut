DOMAIN=storage MINUTES=8 HOST=srv1
TITLE="Phân vùng, filesystem và swap"
DOC=https://man7.org/linux/man-pages/man5/fstab.5.html
read -rd '' TASK <<'EOF'
On srv1, all settings active now and at boot:

1. Make a GPT partition table on /dev/vdb with two partitions: 600 MiB for data, the rest for swap.
2. Format the first one with ext4, label web. Mount it by label at /srv/web, read-write, without access times, and so that programs on it cannot be executed.
3. Use the second one as swap, with priority 10, by UUID.
4. Add a 128 MiB swap file /swapfile2 with priority 5.
EOF
read -rd '' HINT <<'EOF'
Tùy chọn mount: `noatime,noexec`. Trong fstab, độ ưu tiên swap là `pri=10`. File swap phải có quyền 600.
EOF
read -rd '' WHY <<'EOF'
Tên /dev/vdb1 có thể đổi khi thêm đĩa, nên fstab dùng UUID hoặc LABEL. Số ưu tiên swap lớn hơn được dùng trước.
Thử fstab bằng `mount -a` và `swapon -a` trước khi reboot.
EOF
setup() { reset_vms; }
solve() {
parted -s /dev/vdb mklabel gpt mkpart data ext4 1MiB 601MiB mkpart swap linux-swap 601MiB 100%
udevadm settle
mkfs.ext4 -q -L web /dev/vdb1
mkswap /dev/vdb2
dd if=/dev/zero of=/swapfile2 bs=1M count=128 status=none
chmod 600 /swapfile2
mkswap /swapfile2
mkdir -p /srv/web
cat >> /etc/fstab <<EOF
LABEL=web /srv/web ext4 rw,noatime,noexec 0 2
UUID=$(blkid -s UUID -o value /dev/vdb2) none swap sw,pri=10 0 0
/swapfile2 none swap sw,pri=5 0 0
EOF
systemctl daemon-reload
mount -a
swapon -a
swapon --show
}
check() {
  s1 "vdb dùng GPT, phân vùng đầu khoảng 600 MiB" '[ "$(blkid -s PTTYPE -o value /dev/vdb)" = gpt ] && s=$(lsblk -bno SIZE /dev/vdb1) && [ $s -ge 620000000 ] && [ $s -le 640000000 ]'
  s1 "ext4, nhãn web" '[ "$(blkid -s TYPE -o value /dev/vdb1)/$(blkid -s LABEL -o value /dev/vdb1)" = ext4/web ]'
  s1 "/srv/web: noatime, noexec" 'o=$(findmnt -no OPTIONS /srv/web); [[ $o == *noatime* && $o == *noexec* && $o == rw* ]]'
  s1 "fstab dùng LABEL và UUID" 'grep -Eq "^LABEL=\"?web\"? +/srv/web" /etc/fstab && grep -Eq "^UUID=[^ ]+ +(none|swap) +swap" /etc/fstab'
  s1 "Swap phân vùng, ưu tiên 10" 'swapon --show=NAME,PRIO --noheadings | grep -Eq "/dev/vdb2 +10"'
  s1 "Swap file 128 MiB, ưu tiên 5, quyền 600" 'swapon --show=NAME,PRIO --noheadings | grep -Eq "/swapfile2 +5" && [ "$(stat -c %a:%s /swapfile2)" = 600:134217728 ]'
  s1 "fstab hợp lệ" 'findmnt --verify'
}
