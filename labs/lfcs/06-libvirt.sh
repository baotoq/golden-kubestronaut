DOMAIN=operations MINUTES=8 HOST=srv1
TITLE="Quản lý máy ảo bằng virsh"
DOC=https://www.libvirt.org/manpages/virsh.html
read -rd '' TASK <<'EOF'
On srv1. The file /root/web01.xml describes a small virtual machine.

1. Make sure the libvirt daemon runs now and at boot.
2. Define the VM web01 from the file (it must stay defined after a shutdown) and start it.
3. web01 starts by itself when the host boots.
4. Change its maximum memory and its memory to 256 MiB in the persistent configuration, and its CPU count to 2. The change may need a restart of the VM; the VM must run with the new memory.
EOF
read -rd '' HINT <<'EOF'
`virsh define` khác `virsh create`: create chỉ tạo máy tạm. Đổi cấu hình lâu dài: `--config`. `virsh setmaxmem`, `setmem`, `setvcpus --maximum`.
EOF
read -rd '' WHY <<'EOF'
`create` tạo máy ảo tạm, tắt là mất. `define` lưu cấu hình. Đổi với `--config` chỉ có hiệu lực từ lần khởi động sau, nên phải `destroy` rồi `start` (destroy chỉ là tắt điện, không xóa).
EOF
setup() { reset_vms; run_on srv1 <<'E'
systemctl disable -q --now libvirtd libvirtd.socket libvirtd-ro.socket libvirtd-admin.socket 2>/dev/null
A=$(uname -m); M=$([ $A = aarch64 ] && echo virt || echo q35); C=$([ $A = aarch64 ] && echo "<cpu mode='custom'><model>cortex-a57</model></cpu>")
cat >/root/web01.xml <<X1
<domain type='qemu'>
  <name>web01</name>
  <memory unit='MiB'>128</memory>
  <vcpu>1</vcpu>
  <os><type arch='$A' machine='$M'>hvm</type></os>
  $C
  <devices><emulator>/usr/bin/qemu-system-$A</emulator><console type='pty'/></devices>
</domain>
X1
E
}
solve() {
systemctl enable --now libvirtd
virsh define /root/web01.xml
virsh start web01
virsh autostart web01
virsh setmaxmem web01 256M --config
virsh setmem web01 256M --config
virsh setvcpus web01 2 --config --maximum
virsh setvcpus web01 2 --config
virsh destroy web01
virsh start web01
virsh dominfo web01
}
check() {
  s1 "libvirtd đang chạy và tự bật" 'systemctl is-active -q libvirtd && systemctl is-enabled -q libvirtd'
  s1 "web01 đang chạy" '[ "$(virsh domstate web01 | head -1)" = running ]'
  s1 "web01 được lưu lâu dài" 'virsh dominfo web01 | grep -Eq "Persistent: +yes"'
  s1 "web01 tự chạy khi host boot" 'virsh dominfo web01 | grep -Eq "Autostart: +enable"'
  s1 "Bộ nhớ 256 MiB trong cấu hình" 'virsh dumpxml --inactive web01 | grep -q "<memory unit=.KiB.>262144"'
  s1 "Đang chạy với 256 MiB" 'virsh dominfo web01 | grep -Eq "Max memory: +262144"'
  s1 "2 CPU" 'virsh vcpucount web01 --maximum --config | grep -qx 2'
}
