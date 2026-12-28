DOMAIN=networking MINUTES=5 HOST=srv1
TITLE="Đồng bộ giờ với chrony"
DOC=https://chrony-project.org/doc/latest/chrony.conf.html
read -rd '' TASK <<'EOF'
srv2 (192.168.50.20) is a time server. On srv1:

1. Use chrony with 192.168.50.20 as the only time source, with fast first measurements (iburst). Other sources in the configuration must be off. chrony runs now and at boot.
2. The time zone of srv1 is Asia/Ho_Chi_Minh.
3. Write the stratum of the source, as chrony shows it, into /root/stratum.txt
EOF
read -rd '' HINT <<'EOF'
Trên Ubuntu file cấu hình là /etc/chrony/chrony.conf. Xem nguồn: `chronyc sources`. Múi giờ: `timedatectl`.
EOF
read -rd '' WHY <<'EOF'
Dấu `^*` trong `chronyc sources` nghĩa là đang đồng bộ với nguồn đó. `^?` là chưa liên lạc được, thường do firewall chặn UDP 123.
chrony và systemd-timesyncd không chạy cùng lúc. Cài chrony thì timesyncd bị thay thế.
EOF
setup() { reset_vms; on srv2 'grep -q "^allow" /etc/chrony.conf || printf "allow 192.168.50.0/24\nlocal stratum 8\n" >>/etc/chrony.conf; sed -i "/^pool\|^server/d" /etc/chrony.conf; systemctl restart chronyd'; on srv1 'timedatectl set-timezone UTC; systemctl disable -q --now chrony'; }
solve() {
sed -i -E 's/^(pool|server|sourcedir)/#\1/' /etc/chrony/chrony.conf
echo 'server 192.168.50.20 iburst' >> /etc/chrony/chrony.conf
systemctl enable chrony
systemctl restart chrony
timedatectl set-timezone Asia/Ho_Chi_Minh
sleep 12
chronyc sources
chronyc -c sources | grep 192.168.50.20 | cut -d, -f4 > /root/stratum.txt
}
check() {
  WAIT=25 s1 "Đang đồng bộ với srv2" 'chronyc -n sources | grep -Fq "^* 192.168.50.20"'
  s1 "Chỉ có một nguồn" '[ "$(chronyc -c sources | wc -l)" = 1 ]'
  s1 "Có iburst trong cấu hình" 'grep -rhE "^(server|pool) +192.168.50.20 .*iburst" /etc/chrony'
  s1 "chrony tự bật khi boot" 'systemctl is-enabled -q chrony'
  s1 "Múi giờ Việt Nam" '[ "$(timedatectl show -p Timezone --value)" = Asia/Ho_Chi_Minh ]'
  s1 "Đúng stratum" '[ -s /root/stratum.txt ] && [ "$(cat /root/stratum.txt)" = "$(chronyc -c sources | grep 192.168.50.20 | cut -d, -f4)" ]'
}
