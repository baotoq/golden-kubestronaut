DOMAIN=storage MINUTES=8 HOST=srv1
TITLE="LVM: tạo, mở rộng, snapshot"
DOC=https://man7.org/linux/man-pages/man8/lvm.8.html
read -rd '' TASK <<'EOF'
On srv1 the disks /dev/vdb, /dev/vdc and /dev/vdd (1 GiB each) are empty.

1. Create the volume group data from vdb and vdc, with a physical extent size of 8 MiB.
2. Create the logical volume app with 1200 MiB, format it with xfs, and mount it at /srv/app now and at every boot.
3. Add vdd to the volume group. Extend app by 500 MiB, with the filesystem, while it stays mounted.
4. Create a 200 MiB snapshot of app named app-snap.
EOF
read -rd '' HINT <<'EOF'
Kích thước extent: `vgcreate -s`. Mở rộng cả filesystem trong một lệnh: `lvextend -r`. Snapshot: `lvcreate -s`.
EOF
read -rd '' WHY <<'EOF'
Kích thước LV luôn làm tròn lên theo extent (8 MiB): 500 thành 504. `lvextend` thiếu `-r` thì LV lớn hơn nhưng filesystem vẫn như cũ.
xfs chỉ lớn lên được, không thu nhỏ được. ext4 thì được cả hai.
EOF
setup() { reset_vms; }
solve() {
vgcreate -s 8M data /dev/vdb /dev/vdc
lvcreate -y -L 1200M -n app data
mkfs.xfs -q /dev/data/app
mkdir -p /srv/app
echo '/dev/data/app /srv/app xfs defaults 0 0' >> /etc/fstab
systemctl daemon-reload
mount -a
vgextend data /dev/vdd
lvextend -r -L +500M /dev/data/app
lvcreate -y -s -L 200M -n app-snap /dev/data/app
lvs
}
check() {
  s1 "VG data có 3 đĩa, extent 8 MiB" '[ "$(vgs --noheadings --nosuffix --units m -o pv_count,vg_extent_size data | xargs)" = "3 8.00" ]'
  s1 "LV app khoảng 1704 MiB" 's=$(lvs --noheadings --nosuffix --units m -o lv_size data/app | cut -d. -f1 | xargs); [ "$s" -ge 1700 ] && [ "$s" -le 1712 ]'
  s1 "/srv/app là xfs và đang mount" '[ "$(findmnt -no FSTYPE /srv/app)" = xfs ]'
  s1 "Filesystem đã lớn theo LV" '[ "$(df -m --output=size /srv/app | tail -1)" -gt 1550 ]'
  s1 "Có trong fstab" 'grep -E "^[^#]+ /srv/app +xfs" /etc/fstab && findmnt --verify'
  s1 "Có snapshot app-snap của app" '[ "$(lvs --noheadings -o origin data/app-snap | xargs)" = app ]'
}
