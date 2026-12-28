DOMAIN=networking MINUTES=8 HOST=srv1
TITLE="Reverse proxy và load balancer"
DOC=https://docs.haproxy.org/3.0/configuration.html
read -rd '' TASK <<'EOF'
On srv1. Three small web apps run on 127.0.0.1, ports 9001, 9002 and 9003. nginx and haproxy are installed but not running.

1. nginx listens on port 80. Requests for the host app.lab.local go to 127.0.0.1:9001. The app must receive the original Host header and the client address in X-Real-IP.
2. haproxy listens on port 8080 and shares the requests between 9002 and 9003 in turn (round robin). It checks every 2 seconds with GET /health and leaves out a server that does not answer with 200.
3. Both services run now and at boot.
EOF
read -rd '' HINT <<'EOF'
nginx: `proxy_pass`, `proxy_set_header`. Kiểm tra: `nginx -t`.
haproxy: `balance roundrobin`, `option httpchk GET /health`, `server ... check inter 2s`. Kiểm tra: `haproxy -c -f <file>`.
EOF
read -rd '' WHY <<'EOF'
nginx mặc định gửi Host là địa chỉ của backend, nên app chạy theo tên miền sẽ sai. Phải đặt lại header `Host`.
haproxy thiếu chữ `check` thì không kiểm tra sức khỏe, và vẫn gửi request vào server đã chết.
EOF
setup() { reset_vms; run_on srv1 <<'E'
cat >/usr/local/bin/app.py <<P
import http.server, sys
port = int(sys.argv[1])
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers()
        self.wfile.write(f"app {port} host={self.headers.get('Host')} real={self.headers.get('X-Real-IP')}\n".encode())
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", port), H).serve_forever()
P
printf '[Service]\nExecStart=/usr/bin/python3 /usr/local/bin/app.py %%i\n' >/etc/systemd/system/app@.service
systemctl daemon-reload; systemctl start app@9001 app@9002 app@9003
E
}
solve() {
cat > /etc/nginx/sites-available/app <<'EOF'
server {
    listen 80;
    server_name app.lab.local;
    location / {
        proxy_pass http://127.0.0.1:9001;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
EOF
ln -sf /etc/nginx/sites-available/app /etc/nginx/sites-enabled/app
nginx -t
cat >> /etc/haproxy/haproxy.cfg <<'EOF'

frontend web
    bind *:8080
    default_backend apps

backend apps
    balance roundrobin
    option httpchk GET /health
    server app2 127.0.0.1:9002 check inter 2s
    server app3 127.0.0.1:9003 check inter 2s
EOF
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable --now nginx haproxy
systemctl reload nginx
}
check() {
  s2 "nginx chuyển tới app 9001" 'curl -s -m 5 -H "Host: app.lab.local" http://192.168.50.10 | grep -q "app 9001"'
  s2 "App nhận đúng Host và IP của khách" 'curl -s -m 5 -H "Host: app.lab.local" http://192.168.50.10 | grep -q "host=app.lab.local real=192.168.50.20"'
  s2 "haproxy chia đều 9002 và 9003" 'o=$(for i in 1 2 3 4; do curl -s -m 5 http://192.168.50.10:8080; done); [ $(grep -c "app 9002" <<<"$o") = 2 ] && [ $(grep -c "app 9003" <<<"$o") = 2 ]'
  s1 "Tắt 9002 thì haproxy chỉ dùng 9003" 'systemctl stop app@9002; sleep 9; o=$(for i in 1 2 3 4; do curl -s -m 5 http://127.0.0.1:8080; done); systemctl start app@9002; sleep 6; [ $(grep -c "app 9003" <<<"$o") = 4 ]'
  s1 "Cả hai chạy và tự bật khi boot" 'systemctl is-active -q nginx haproxy && systemctl is-enabled -q nginx && systemctl is-enabled -q haproxy'
}
