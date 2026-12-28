# Phòng lab LFCS: 2 máy ảo thật chạy bằng QEMU trong container.
#   srv1: Ubuntu 24.04, 3 đĩa trống, 4 card mạng.   srv2: AlmaLinux 9, có SELinux.
# Dựng xong thì chụp lại trạng thái "clean". Mỗi bài lab quay về trạng thái đó trong vài giây.
V=/work/vm; ARCH=$(uname -m)
UBUNTU=https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-$([ "$ARCH" = aarch64 ] && echo arm64 || echo amd64).img
ALMA=https://repo.almalinux.org/almalinux/9/cloud/$ARCH/images/AlmaLinux-9-GenericCloud-latest.$ARCH.qcow2
VMS="srv1 srv2"

env_up() {
  mkdir -p $V; [ -f $V/key ] || ssh-keygen -q -t ed25519 -N '' -f $V/key
  ssh_config
  if [ ! -f $V/ready ]; then
    pkill qemu-system; sleep 1; rm -f $V/*.qcow2 $V/*.iso
    local u; for u in "srv1 $UBUNTU" "srv2 $ALMA"; do set -- $u
      [ -f "$V/$1.base" ] || { echo "Tải máy ảo $1 (khoảng 600 MB)…"; curl -fL --progress-bar -o "$V/$1.part" "$2" && mv "$V/$1.part" "$V/$1.base" || die "Không tải được $2"; }
      qemu-img create -q -f qcow2 -F qcow2 -b "$V/$1.base" "$V/$1.qcow2" 12G
      seed "$1"
    done
    local d; for d in b c d; do qemu-img create -q -f qcow2 "$V/srv1-$d.qcow2" 1G; done
    qemu-img create -q -f qcow2 $V/srv2-b.qcow2 1G
    local h; for h in $VMS; do boot "$h"; done
    echo "Đang cài đặt 2 máy ảo. Lần đầu mất vài phút, có KVM thì nhanh hơn…"
    for h in $VMS; do wait_ssh "$h" 900 && on "$h" 'cloud-init status --wait >/dev/null; test -f /root/provisioned' || die "$h cài đặt lỗi. Xem: ssh $h cat /var/log/cloud-init-output.log"; done
    for h in $VMS; do on "$h" 'sync; echo 3 >/proc/sys/vm/drop_caches; rm -f /root/provisioned'; mon "$h" "savevm clean"; done
    touch $V/ready
  fi
  ensure
}
env_down() { pkill qemu-system; }

ssh_config() {
  mkdir -p ~/.ssh; local i=1 h
  for h in $VMS; do printf 'Host %s\n  HostName 127.0.0.1\n  Port 220%s\n' "$h" $i; i=$((i + 1)); done >~/.ssh/config
  printf 'Host *\n  User root\n  IdentityFile %s\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n  LogLevel ERROR\n  ConnectTimeout 5\n' $V/key >>~/.ssh/config
  chmod 600 ~/.ssh/config
}
on() { local h=$1; shift; ssh -n "$h" "$@"; }                       # on srv1 '<lệnh>'
run_on() { ssh "$1" 'bash -s'; }                                     # run_on srv1 <<'E' … E
mon() { printf '%s\n' "$2" | nc -N -U "$V/$1.mon" | tail -n +2 | grep -a Error; [ "${PIPESTATUS[1]}" = 0 ]; }
wait_ssh() { local end=$((SECONDS + ${2:-60})); until on "$1" true 2>/dev/null; do ((SECONDS < end)) || return 1; sleep 2; done; }
up() { [ -S "$V/$1.mon" ] && pgrep -f "name $1 " >/dev/null; }

boot() { # boot <vm> [tham số thêm]
  local h=$1 n=${1#srv} cpu=max m="q35" fw=() d nics=() accel=tcg,thread=multi; shift
  [ "$ARCH" = aarch64 ] && { cpu=cortex-a76 m=virt fw=(-bios /usr/share/qemu-efi-aarch64/QEMU_EFI.fd); }
  [ -w /dev/kvm ] && accel=kvm cpu=host
  local disks=(-drive "file=$V/$h.qcow2,if=virtio,discard=unmap"); for d in b c d; do [ -f "$V/$h-$d.qcow2" ] && disks+=(-drive "file=$V/$h-$d.qcow2,if=virtio"); done
  [ "$h" = srv1 ] && nics=(-netdev hubport,id=x1,hubid=9 -device virtio-net-pci,netdev=x1,mac=52:54:00:00:01:03 -netdev hubport,id=x2,hubid=9 -device virtio-net-pci,netdev=x2,mac=52:54:00:00:01:04)
  rm -f "$V/$h.mon"
  "qemu-system-$ARCH" -name "$h " -machine $m -accel $accel -cpu $cpu "${fw[@]}" -smp 2 -m 1536 -display none -serial "file:$V/$h.log" \
    -monitor "unix:$V/$h.mon,server,nowait" "${disks[@]}" -drive "file=$V/$h.iso,if=virtio,format=raw,readonly=on" \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:220$n-:22" -device "virtio-net-pci,netdev=n0,mac=52:54:00:00:0$n:01" \
    -netdev socket,id=n1,mcast=230.0.0.7:7007 -device "virtio-net-pci,netdev=n1,mac=52:54:00:00:0$n:02" "${nics[@]}" \
    -daemonize "$@" >/dev/null || die "Không bật được $h"
}
ensure() { local h; ssh_config; for h in $VMS; do up "$h" || boot "$h" -loadvm clean; wait_ssh "$h" 120 || die "$h không trả lời"; on "$h" "date -s @$(date +%s) >/dev/null"; done; }
# reset_vms: đưa cả hai máy về trạng thái sạch
reset_vms() {
  pkill slapd; pkill qemu-nbd
  local h; for h in $VMS; do up "$h" && mon "$h" "loadvm clean"; done
  ensure
}

seed() { # tạo đĩa cấu hình cloud-init cho máy $1
  local h=$1 n=${1#srv} t; t=$(mktemp -d)
  echo "instance-id: $h
local-hostname: $h" >"$t/meta-data"
  cat >"$t/network-config" <<Y
version: 2
ethernets:
  mgmt0: {match: {macaddress: "52:54:00:00:0$n:01"}, set-name: mgmt0, dhcp4: true}
  lan0: {match: {macaddress: "52:54:00:00:0$n:02"}, set-name: lan0, addresses: [192.168.50.$((n * 10))/24]}
Y
  [ "$h" = srv1 ] && cat >>"$t/network-config" <<Y
  spare1: {match: {macaddress: "52:54:00:00:01:03"}, set-name: spare1, optional: true}
  spare2: {match: {macaddress: "52:54:00:00:01:04"}, set-name: spare2, optional: true}
Y
  cat >"$t/user-data" <<Y
#cloud-config
disable_root: false
ssh_pwauth: false
users: [{name: root, ssh_authorized_keys: ["$(cat $V/key.pub)"]}]
package_update: true
runcmd:
- [bash, -c, "echo '192.168.50.10 srv1' >>/etc/hosts; echo '192.168.50.20 srv2' >>/etc/hosts"]
- [bash, /root/provision.sh]
write_files:
- path: /root/provision.sh
  encoding: b64
  content: $(base64 -w0 "$root/env/lfcs-$h.sh")
Y
  # mạng công ty soi TLS: đặt CA ở /work/extra-ca.crt trước khi dựng
  if [ -f /work/extra-ca.crt ]; then
    if [ "$h" = srv1 ]; then printf 'ca_certs:\n  trusted:\n  - |\n'; sed 's/^/    /' /work/extra-ca.crt
    else printf -- '- path: /etc/pki/ca-trust/source/anchors/extra.crt\n  content: |\n'; sed 's/^/    /' /work/extra-ca.crt; fi >>"$t/user-data"
  fi
  xorriso -as mkisofs -quiet -V cidata -J -r -o "$V/$h.iso" "$t" 2>/dev/null; rm -rf "$t"
}
WAIT=${WAIT:-3}
# s1 <mô tả> '<lệnh trên srv1>': một mục chấm bài. s2: trên srv2.
s1() { want "$1" on srv1 "$2"; }
s2() { want "$1" on srv2 "$2"; }
