DOMAIN=users MINUTES=9 HOST=srv1
TITLE="Dùng tài khoản từ LDAP"
DOC=https://sssd.io/docs/ldap/ldap-provider.html
read -rd '' TASK <<'EOF'
An LDAP server runs at ldap://10.0.2.2:1389 with the base dc=lab,dc=local. Users are in ou=people and groups in ou=groups. Anonymous read is allowed. The connection has no TLS (lab only).

On srv1, with SSSD:
1. The LDAP user huong is known to the system: id huong shows uid 5001 and the group ops.
2. The home directory of an LDAP user is created at the first login.
3. SSSD runs now and at boot. Local users still work.
EOF
read -rd '' HINT <<'EOF'
/etc/sssd/sssd.conf phải có quyền 600. Trong [domain/...]: `id_provider = ldap`, `ldap_uri`, `ldap_search_base`.
Tạo home: `pam-auth-update --enable mkhomedir`.
EOF
read -rd '' WHY <<'EOF'
/etc/nsswitch.conf quyết định tìm user ở đâu, `files sss` là file trước rồi tới SSSD. File cấu hình không đúng quyền 600 thì SSSD không chịu chạy.
Kiểm tra bằng `getent passwd huong`, vì lệnh này đi đúng đường mà hệ thống dùng.
EOF
setup() {
  reset_vms; rm -rf /tmp/ldap; mkdir -p /tmp/ldap/db
  cat >/tmp/ldap/slapd.conf <<'Y'
include /etc/ldap/schema/core.schema
include /etc/ldap/schema/cosine.schema
include /etc/ldap/schema/nis.schema
modulepath /usr/lib/ldap
moduleload back_mdb
pidfile /tmp/ldap/pid
database mdb
suffix "dc=lab,dc=local"
rootdn "cn=admin,dc=lab,dc=local"
rootpw secret
directory /tmp/ldap/db
Y
  slapadd -f /tmp/ldap/slapd.conf <<'Y'
dn: dc=lab,dc=local
objectClass: dcObject
objectClass: organization
o: lab
dc: lab

dn: ou=people,dc=lab,dc=local
objectClass: organizationalUnit
ou: people

dn: ou=groups,dc=lab,dc=local
objectClass: organizationalUnit
ou: groups

dn: uid=huong,ou=people,dc=lab,dc=local
objectClass: account
objectClass: posixAccount
uid: huong
cn: Huong
uidNumber: 5001
gidNumber: 5000
homeDirectory: /home/huong
loginShell: /bin/bash

dn: cn=ops,ou=groups,dc=lab,dc=local
objectClass: posixGroup
cn: ops
gidNumber: 5000
memberUid: huong
Y
  slapd -f /tmp/ldap/slapd.conf -h ldap://0.0.0.0:1389; on srv1 'rm -f /etc/sssd/sssd.conf'
}
solve() {
ldapsearch -x -H ldap://10.0.2.2:1389 -b dc=lab,dc=local uid=huong
cat > /etc/sssd/sssd.conf <<'EOF'
[sssd]
services = nss, pam
domains = lab

[domain/lab]
id_provider = ldap
auth_provider = ldap
ldap_uri = ldap://10.0.2.2:1389
ldap_search_base = dc=lab,dc=local
EOF
chmod 600 /etc/sssd/sssd.conf
grep -E '^(passwd|group)' /etc/nsswitch.conf
pam-auth-update --enable mkhomedir
systemctl enable sssd
systemctl restart sssd
sleep 2
id huong
}
check() {
  s1 "Hệ thống thấy huong, uid 5001, nhóm ops" 'id huong | grep -q "uid=5001(huong)" && id huong | grep -q ops'
  s1 "huong đến từ LDAP, không phải tạo tay" '! grep -q "^huong:" /etc/passwd && getent passwd huong'
  s1 "Lần đăng nhập đầu tạo thư mục home" 'su - huong -c pwd | grep -qx /home/huong && [ "$(stat -c %U /home/huong)" = huong ]'
  s1 "SSSD chạy và tự bật khi boot" 'systemctl is-active -q sssd && systemctl is-enabled -q sssd'
  s1 "User trên máy vẫn chạy" 'id root && id ubuntu || id root'
}
