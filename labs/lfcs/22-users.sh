DOMAIN=users MINUTES=8 HOST=srv1
TITLE="User, group, sudo, giới hạn và môi trường"
DOC=https://man7.org/linux/man-pages/man8/useradd.8.html
read -rd '' TASK <<'EOF'
On srv1:

1. Create the group dev with GID 3000. Create the user minh: UID 3001, primary group dev, extra group adm, shell /bin/bash, with a home directory. The password must be changed every 60 days, with a warning 10 days before.
2. Create the user backup2, a system account that cannot log in.
3. Members of dev may run only /usr/bin/systemctl restart nginx with sudo, without a password.
4. Members of dev: at most 50 processes (hard limit) and 2048 open files (soft limit).
5. All users get the variable APP_ENV=production at login. New users get a file notes.txt in their home directory. (minh too.)
EOF
read -rd '' HINT <<'EOF'
`chage`, `/etc/sudoers.d/` (kiểm tra bằng `visudo -c`), `/etc/security/limits.d/`, `/etc/profile.d/`, `/etc/skel`.
Tạo file trong /etc/skel trước khi tạo minh.
EOF
read -rd '' WHY <<'EOF'
/etc/skel chỉ được chép lúc tạo user, nên phải làm trước. File sudoers sai cú pháp có thể khóa luôn sudo, vì vậy luôn kiểm tra bằng `visudo -cf`.
Trong limits, `@dev` là nhóm. `soft` là mức đang dùng, `hard` là trần mà user tự nâng được tới.
EOF
setup() { reset_vms; }
solve() {
touch /etc/skel/notes.txt
echo 'export APP_ENV=production' > /etc/profile.d/app.sh
groupadd -g 3000 dev
useradd -m -u 3001 -g dev -G adm -s /bin/bash minh
chage -M 60 -W 10 minh
useradd -r -s /usr/sbin/nologin backup2
echo '%dev ALL=(root) NOPASSWD: /usr/bin/systemctl restart nginx' > /etc/sudoers.d/dev
chmod 440 /etc/sudoers.d/dev
visudo -cf /etc/sudoers.d/dev
cat > /etc/security/limits.d/dev.conf <<'EOF'
@dev hard nproc 50
@dev soft nofile 2048
EOF
}
check() {
  s1 "minh: UID 3001, nhóm dev (3000), thêm adm" '[ "$(id -u minh)" = 3001 ] && [ "$(id -g minh)" = 3000 ] && [ "$(id -gn minh)" = dev ] && id -nG minh | grep -qw adm'
  s1 "Shell bash, có home, có notes.txt" 'getent passwd minh | grep -q ":/bin/bash$" && test -f /home/minh/notes.txt && test -f /etc/skel/notes.txt'
  s1 "Đổi mật khẩu 60 ngày, báo trước 10 ngày" '[ "$(getent shadow minh | cut -d: -f5,6)" = 60:10 ]'
  s1 "backup2 là tài khoản hệ thống, không đăng nhập được" '[ "$(id -u backup2)" -lt 1000 ] && getent passwd backup2 | grep -Eq "(nologin|false)$"'
  s1 "minh restart được nginx bằng sudo" 'sudo -u minh sudo -n -l /usr/bin/systemctl restart nginx'
  s1 "minh không sudo được lệnh khác" '! sudo -u minh sudo -n -l /usr/bin/systemctl stop nginx && ! sudo -u minh sudo -n true'
  s1 "Giới hạn tiến trình và file mở" '[ "$(su - minh -c "ulimit -Hu; ulimit -Sn" | xargs)" = "50 2048" ]'
  s1 "APP_ENV có khi đăng nhập" '[ "$(su - minh -c "echo \$APP_ENV")" = production ]'
}
