DOMAIN=users MINUTES=7 HOST=srv1
TITLE="Thư mục dùng chung: setgid, sticky và ACL"
DOC=https://man7.org/linux/man-pages/man1/setfacl.1.html
read -rd '' TASK <<'EOF'
On srv1 the users lan, nam and khach exist. lan and nam are in the group team.

1. /srv/team belongs to root:team. Members of team can create files there. New files get the group team automatically. A user can delete only their own files. Others have no access.
2. The user khach is not in team, but can read everything in /srv/team, old and new files. khach cannot write. Use ACLs.
3. The existing file /srv/team/report.txt: nam must have no access to it at all. All others keep their rights.
EOF
read -rd '' HINT <<'EOF'
setgid là số 2, sticky là số 1 ở đầu quyền. ACL cho file mới: ACL mặc định `setfacl -d`. Quyền `X` (chữ hoa) chỉ thêm x cho thư mục.
EOF
read -rd '' WHY <<'EOF'
ACL thường chỉ áp cho file đang có. File tạo sau này cần ACL mặc định (`-d`) trên thư mục.
Luật cho user cụ thể được xét trước nhóm, nên `u:nam:---` chặn được nam dù nhóm team có quyền.
EOF
setup() { reset_vms; run_on srv1 <<'E'
groupadd team; for u in lan nam khach; do useradd -m -s /bin/bash $u; done; usermod -aG team lan; usermod -aG team nam
mkdir -p /srv/team/old; echo report >/srv/team/report.txt; echo old >/srv/team/old/a.txt; chown -R lan:team /srv/team; chmod -R u=rwX,g=rwX,o= /srv/team; chown root:root /srv/team; chmod 755 /srv/team
E
}
solve() {
chown root:team /srv/team
chmod 3770 /srv/team
setfacl -R -m u:khach:rX /srv/team
setfacl -R -d -m u:khach:rX /srv/team
setfacl -m u:nam:--- /srv/team/report.txt
getfacl /srv/team /srv/team/report.txt
}
check() {
  s1 "Đúng chủ và nhóm, người khác không vào được" '[ "$(stat -c %U:%G /srv/team)" = root:team ] && [ "$(stat -c %a /srv/team | tail -c 2)" = 0 ]'
  s1 "File mới tự thuộc nhóm team" 'sudo -u lan touch /srv/team/t1 && [ "$(stat -c %G /srv/team/t1)" = team ]'
  s1 "nam không xóa được file của lan" 'sudo -u lan touch /srv/team/t2; ! sudo -u nam rm -f /srv/team/t2 && test -e /srv/team/t2'
  s1 "khach đọc được file cũ" 'sudo -u khach cat /srv/team/old/a.txt'
  s1 "khach đọc được file mới" 'echo x | sudo -u lan tee /srv/team/t3 >/dev/null; sudo -u khach cat /srv/team/t3'
  s1 "khach không ghi được" '! sudo -u khach touch /srv/team/t4 && ! sudo -u khach sh -c "echo y >>/srv/team/old/a.txt"'
  s1 "nam không đọc được report.txt, lan và khach vẫn đọc được" '! sudo -u nam cat /srv/team/report.txt && sudo -u lan cat /srv/team/report.txt && sudo -u khach cat /srv/team/report.txt'
}
