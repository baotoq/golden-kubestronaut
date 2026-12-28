DOMAIN=operations MINUTES=9 HOST=srv1
TITLE="Container với Podman: build, chạy, tự bật"
DOC=https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html
read -rd '' TASK <<'EOF'
On srv1 (needs internet access for the base image docker.io/library/busybox:1.37):

1. In /root/site there is an index.html. Write a Containerfile there: base image busybox 1.37, copy index.html to /www, run: httpd -f -p 8080 -h /www. Build it as localhost/site:1.0
2. Run it as container site: host port 8088 goes to port 8080, the host folder /srv/logs is mounted at /logs, memory limit 64 MB.
3. Create the Quadlet file /etc/containers/systemd/site2.container so that systemd runs the same image as service site2 on host port 8089, also after a reboot.
EOF
read -rd '' HINT <<'EOF'
Quadlet: khối `[Container]` với `Image=`, `PublishPort=`, và khối `[Install]` với `WantedBy=multi-user.target`. Rồi `systemctl daemon-reload` và `systemctl start site2`.
EOF
read -rd '' WHY <<'EOF'
Podman không có daemon nên container không tự chạy lại sau reboot. Quadlet biến file .container thành service của systemd.
Service do Quadlet sinh ra không dùng `systemctl enable` được. Phần `[Install]` trong file .container làm việc đó.
EOF
setup() { reset_vms; on srv1 'mkdir -p /root/site /srv/logs; echo "<h1>site ok</h1>" >/root/site/index.html'; }
solve() {
cat > /root/site/Containerfile <<'EOF'
FROM docker.io/library/busybox:1.37
COPY index.html /www/index.html
EXPOSE 8080
CMD ["httpd", "-f", "-p", "8080", "-h", "/www"]
EOF
podman build -t localhost/site:1.0 /root/site
podman run -d --name site -p 8088:8080 -v /srv/logs:/logs --memory 64m localhost/site:1.0
mkdir -p /etc/containers/systemd
cat > /etc/containers/systemd/site2.container <<'EOF'
[Unit]
Description=Site 2

[Container]
Image=localhost/site:1.0
PublishPort=8089:8080

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl start site2
}
check() {
  s1 "Có image localhost/site:1.0" 'podman image exists localhost/site:1.0'
  s1 "Container site trả lời ở cổng 8088" 'curl -s -m 5 localhost:8088 | grep -q "site ok"'
  s1 "/srv/logs được mount vào /logs" 'podman inspect site --format "{{range .Mounts}}{{.Source}}:{{.Destination}} {{end}}" | grep -q "/srv/logs:/logs"'
  s1 "Giới hạn 64 MB" '[ "$(podman inspect site --format "{{.HostConfig.Memory}}")" = 67108864 ]'
  s1 "Service site2 đang chạy" 'systemctl is-active -q site2'
  s1 "site2 trả lời ở cổng 8089" 'curl -s -m 5 localhost:8089 | grep -q "site ok"'
  s1 "site2 tự chạy sau reboot" 'ls /run/systemd/generator/multi-user.target.wants/site2.service'
}
