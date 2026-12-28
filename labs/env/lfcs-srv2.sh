#!/bin/bash
# Cài sẵn đồ nghề cho srv2 (AlmaLinux).
set -e
update-ca-trust
systemctl disable --now dnf-makecache.timer || true
dnf install -y -q nfs-utils httpd policycoreutils-python-utils setroubleshoot-server firewalld bind-utils tar rsync python3 tcpdump
systemctl disable --now httpd nfs-server 2>/dev/null || true
systemctl enable --now firewalld
firewall-cmd -q --permanent --zone=trusted --add-interface=lan0; firewall-cmd -q --reload
dnf clean all
touch /root/provisioned
