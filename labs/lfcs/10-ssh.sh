DOMAIN=networking MINUTES=9 HOST=srv1
TITLE="Cấu hình SSH server và client"
DOC=https://man7.org/linux/man-pages/man5/sshd_config.5.html
read -rd '' TASK <<'EOF'
Client is srv1, server is srv2. The user deploy exists on both.

1. On srv1, create an ed25519 key without passphrase for deploy. Let deploy log in from srv1 to srv2 with it.
2. On srv2: password login is off, root may log in only with a key, and deploy may not use TCP forwarding. Do not lock yourself out: check the configuration before you reload sshd.
3. On srv1: when deploy types "ssh prod", it connects to 192.168.50.20 as deploy with this key.

From srv1 you can reach srv2 as root with: ssh root@srv2
EOF
read -rd '' HINT <<'EOF'
Quy tắc riêng cho một người: khối `Match User deploy`, đặt cuối file. Kiểm tra cú pháp: `sshd -t`. Xem kết quả thật: `sshd -T -C user=deploy,host=x,addr=x`.
EOF
read -rd '' WHY <<'EOF'
sshd dùng giá trị đầu tiên nó gặp, nên file trong /etc/ssh/sshd_config.d được đọc trước và thắng file chính. Luôn xem bằng `sshd -T`.
Khóa không chạy thì thường do quyền: ~/.ssh phải là 700, authorized_keys phải là 600 và đúng chủ.
EOF
setup() { reset_vms; on srv1 'useradd -m -s /bin/bash deploy; [ -f /root/.ssh/id_ed25519 ] || ssh-keygen -q -t ed25519 -N "" -f /root/.ssh/id_ed25519; printf "Host srv2 192.168.50.20\n StrictHostKeyChecking accept-new\n" >/root/.ssh/config'
  local k; k=$(on srv1 'cat /root/.ssh/id_ed25519.pub'); on srv2 "useradd -m deploy; echo '$k' >>/root/.ssh/authorized_keys; printf 'PasswordAuthentication yes\nPermitRootLogin yes\n' >/etc/ssh/sshd_config.d/50-lab.conf; rm -f /etc/ssh/sshd_config.d/50-cloud-init.conf; systemctl reload sshd"; }
solve() {
sudo -u deploy ssh-keygen -q -t ed25519 -N '' -f /home/deploy/.ssh/id_ed25519
KEY=$(cat /home/deploy/.ssh/id_ed25519.pub)
ssh root@srv2 bash -s <<EOF
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
echo '$KEY' > /home/deploy/.ssh/authorized_keys
chown deploy:deploy /home/deploy/.ssh/authorized_keys
chmod 600 /home/deploy/.ssh/authorized_keys
restorecon -R /home/deploy/.ssh
cat > /etc/ssh/sshd_config.d/50-lab.conf <<'CONF'
PasswordAuthentication no
PermitRootLogin prohibit-password
Match User deploy
    AllowTcpForwarding no
CONF
sshd -t && systemctl reload sshd
EOF
cat > /home/deploy/.ssh/config <<'EOF'
Host prod
    HostName 192.168.50.20
    User deploy
    IdentityFile ~/.ssh/id_ed25519
EOF
chown deploy:deploy /home/deploy/.ssh/config
chmod 600 /home/deploy/.ssh/config
sudo -u deploy ssh -o StrictHostKeyChecking=accept-new prod id
}
T='sshd -T -C user=deploy,host=srv1,addr=192.168.50.10'
check() {
  s1 "deploy có khóa ed25519" 'test -f /home/deploy/.ssh/id_ed25519.pub'
  s1 "deploy gõ ssh prod vào được srv2" '[ "$(sudo -u deploy ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new prod whoami)" = deploy ]'
  s2 "Tắt đăng nhập bằng mật khẩu" "$T | grep -qx 'passwordauthentication no'"
  s2 "root chỉ vào bằng khóa" "$T | grep -Eqx 'permitrootlogin (prohibit-password|without-password)'"
  s2 "deploy không dùng được TCP forwarding" "$T | grep -qx 'allowtcpforwarding no'"
  s2 "Người khác không bị ảnh hưởng" "sshd -T -C user=root,host=srv1,addr=192.168.50.10 | grep -qx 'allowtcpforwarding yes'"
}
