DOMAIN=essential MINUTES=8 HOST=srv1
TITLE="Chứng chỉ TLS với openssl"
DOC=https://docs.openssl.org/master/man1/openssl-x509/
read -rd '' TASK <<'EOF'
On srv1 in /root/tls:

1. Create the self-signed certificate self.crt with the key self.key: RSA 4096 bit, no passphrase, CN=srv1.lab.local, valid for 365 days.
2. Create the key web.key (RSA 2048) and the signing request web.csr with CN=web.lab.local and the alternative names web.lab.local and www.lab.local.
3. Sign web.csr with the CA in /root/tls/ca.crt and ca.key. Result: web.crt, valid for 90 days, with both alternative names.
4. The files a.crt, b.crt and c.crt exist, and one key: x.key. Write the name of the certificate that belongs to x.key into match.txt, and the name of the certificate that is expired into expired.txt
EOF
read -rd '' HINT <<'EOF'
SAN trong CSR: `-addext "subjectAltName=..."`. Lúc ký, `openssl x509 -req` cần `-copy_extensions copy`, nếu không SAN bị mất.
So khóa: so sánh public key của cả hai. Hết hạn: `-checkend 0`.
EOF
read -rd '' WHY <<'EOF'
Trình duyệt chỉ nhìn SAN, bỏ qua CN. Ký CSR mà quên chép extension là lỗi hay gặp nhất.
Khóa và chứng chỉ là một cặp khi public key trùng nhau: `openssl x509 -pubkey` và `openssl pkey -pubout`.
EOF
setup() { reset_vms; run_on srv1 <<'E'
rm -rf /root/tls; mkdir /root/tls; cd /root/tls
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=Lab CA" -keyout ca.key -out ca.crt 2>/dev/null
for n in a b c; do openssl req -newkey rsa:2048 -nodes -subj "/CN=$n" -keyout $n.k -out $n.r 2>/dev/null; done
openssl x509 -req -in a.r -CA ca.crt -CAkey ca.key -days 30 -out a.crt 2>/dev/null
openssl x509 -req -in b.r -CA ca.crt -CAkey ca.key -days 30 -out b.crt 2>/dev/null
openssl req -x509 -key c.k -subj /CN=c -days 30 -out c.crt
printf '[ca]\ndefault_ca=d\n[d]\ndatabase=/tmp/i\nserial=/tmp/s\nnew_certs_dir=/tmp\ndefault_md=sha256\npolicy=p\n[p]\ncommonName=supplied\n' >/tmp/ca.cnf; :>/tmp/i; echo 01 >/tmp/s
openssl ca -batch -config /tmp/ca.cnf -cert ca.crt -keyfile ca.key -startdate 20240101000000Z -enddate 20240201000000Z -in c.r -out c.crt -notext 2>/dev/null
mv b.k x.key; rm -f a.k c.k *.r
E
}
solve() {
cd /root/tls
openssl req -x509 -newkey rsa:4096 -nodes -days 365 -subj /CN=srv1.lab.local -keyout self.key -out self.crt
openssl req -newkey rsa:2048 -nodes -subj /CN=web.lab.local \
  -addext 'subjectAltName=DNS:web.lab.local,DNS:www.lab.local' -keyout web.key -out web.csr
openssl x509 -req -in web.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 90 -copy_extensions copy -out web.crt
for c in a b c; do
  [ "$(openssl x509 -in $c.crt -noout -pubkey)" = "$(openssl pkey -in x.key -pubout)" ] && echo $c.crt > match.txt
  openssl x509 -in $c.crt -noout -checkend 0 >/dev/null || echo $c.crt > expired.txt
done
cat match.txt expired.txt
}
days() { echo "d=\$(( (\$(date -d \"\$(openssl x509 -in /root/tls/$1 -noout -enddate | cut -d= -f2)\" +%s) - \$(date +%s)) / 86400 )); [ \$d -ge $(($2 - 1)) ] && [ \$d -le $2 ]"; }
check() {
  s1 "self.crt: đúng CN, RSA 4096, 365 ngày" "openssl x509 -in /root/tls/self.crt -noout -subject | grep -q 'srv1.lab.local' && openssl x509 -in /root/tls/self.crt -noout -text | grep -q '4096 bit' && $(days self.crt 365)"
  s1 "self.key không có mật khẩu và đúng cặp" 'cd /root/tls && [ "$(openssl pkey -in self.key -passin pass: -pubout)" = "$(openssl x509 -in self.crt -noout -pubkey)" ]'
  s1 "web.csr có đủ 2 tên" 'openssl req -in /root/tls/web.csr -noout -text | grep -q "DNS:web.lab.local, DNS:www.lab.local"'
  s1 "web.crt do CA ký, còn đủ 2 tên" 'cd /root/tls && openssl verify -CAfile ca.crt web.crt && openssl x509 -in web.crt -noout -ext subjectAltName | grep -q "DNS:web.lab.local, DNS:www.lab.local"'
  s1 "web.crt 90 ngày" "$(days web.crt 90)"
  s1 "Đúng chứng chỉ của x.key" '[ "$(cat /root/tls/match.txt)" = b.crt ]'
  s1 "Đúng chứng chỉ hết hạn" '[ "$(cat /root/tls/expired.txt)" = c.crt ]'
}
