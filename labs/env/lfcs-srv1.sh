#!/bin/bash
# Cài sẵn đồ nghề cho srv1 (Ubuntu). Dịch vụ được tắt để bài lab tự bật.
set -e
export DEBIAN_FRONTEND=noninteractive
systemctl disable --now unattended-upgrades apt-daily.timer apt-daily-upgrade.timer snapd.socket snapd 2>/dev/null || true
# dựng lại initramfs rất lâu khi máy ảo chạy giả lập, và ở đây không cần
mv /usr/sbin/update-initramfs /usr/sbin/update-initramfs.off; ln -s /bin/true /usr/sbin/update-initramfs
Q=$([ "$(uname -m)" = aarch64 ] && echo qemu-system-arm || echo qemu-system-x86)
apt-get install -y --no-install-recommends lvm2 mdadm xfsprogs nfs-common nbd-client autofs acl haproxy nginx-light nftables git \
  podman aardvark-dns chrony sysstat iotop lsof parted at cron tcpdump dnsutils net-tools make gcc \
  sssd-ldap libnss-sss libpam-sss ldap-utils libvirt-daemon-system libvirt-clients $Q linux-modules-extra-$(uname -r)
systemctl disable --now haproxy nginx autofs nbd-client chrony libvirtd mdmonitor sssd 2>/dev/null || true
apt-get clean
mv -f /usr/sbin/update-initramfs.off /usr/sbin/update-initramfs
touch /root/provisioned
