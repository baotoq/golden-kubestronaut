DOMAIN=operations MINUTES=6 HOST=srv1
TITLE="Gói phần mềm: tìm, cài, kiểm tra, giữ phiên bản"
DOC=https://manpages.ubuntu.com/manpages/noble/man8/apt.8.html
read -rd '' TASK <<'EOF'
On srv1 (Ubuntu, needs internet access):

1. Install the package tree. Write its version into /root/tree-version.txt
2. Which installed package owns the file /usr/bin/ss? Write its name into /root/owner.txt
3. A file of the package rsync was changed by somebody. Write the path of this file into /root/changed.txt, then repair the package.
4. The package git must not be upgraded by apt upgrade.
EOF
read -rd '' HINT <<'EOF'
`dpkg -S <file>`, `dpkg -V <gói>`, `dpkg-query -W -f '${Version}'`, `apt-mark`. Sửa gói: `apt-get install --reinstall`.
EOF
read -rd '' WHY <<'EOF'
`dpkg -V` so checksum với lúc cài, chỉ in ra file bị đổi. Bên họ Red Hat các lệnh tương ứng là `rpm -qf`, `rpm -V`, `dnf reinstall`.
EOF
setup() { reset_vms; on srv1 'f=$(dpkg -L rsync | grep -m1 /usr/bin/rrsync || echo /usr/bin/rsync); echo "#x" >>$f'; }
solve() {
apt-get update -qq
apt-get install -y -qq tree
dpkg-query -W -f '${Version}\n' tree > /root/tree-version.txt
dpkg -S /usr/bin/ss || dpkg -S /bin/ss
echo iproute2 > /root/owner.txt
dpkg -V rsync
dpkg -V rsync | awk '{print $NF}' | head -1 > /root/changed.txt
apt-get install -y -qq --reinstall rsync
apt-mark hold git
}
check() {
  s1 "tree đã cài" 'command -v tree'
  s1 "Đúng phiên bản tree" '[ "$(cat /root/tree-version.txt)" = "$(dpkg-query -W -f "\${Version}" tree)" ]'
  s1 "Đúng gói chứa ss" '[ "$(cat /root/owner.txt)" = iproute2 ]'
  s1 "Đúng file bị đổi" 'grep -Eq "^/usr/bin/r?rsync$" /root/changed.txt'
  s1 "rsync đã được sửa lành" '[ -z "$(dpkg -V rsync)" ]'
  s1 "git bị giữ phiên bản" 'apt-mark showhold | grep -qx git'
}
