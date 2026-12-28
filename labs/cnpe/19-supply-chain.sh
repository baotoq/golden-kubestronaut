DOMAIN=security MINUTES=10
TITLE="Quét lỗ hổng và SBOM trong pipeline"
DOC=https://trivy.dev/latest/docs/
read -rd '' TASK <<'EOF'
The command trivy is installed.

1. Write an SBOM of the image nginx:1.19-alpine in the CycloneDX format into /work/sbom.json. Write the version of its package openssl or libssl1.1 (take libssl1.1) into /work/ssl.txt
2. Write the script /work/gate.sh with one parameter, an image. It must end with the exit code 1 when the image has a CRITICAL vulnerability that already has a fix, and with 0 when not. Vulnerabilities without a fix do not count.
3. Test it: nginx:1.19-alpine must fail, registry.k8s.io/pause:3.10 must pass.
4. The manifest /work/app.yaml has insecure settings. Repair it until trivy config finds no HIGH or CRITICAL problem in it. Do not remove the container.
EOF
read -rd '' HINT <<'EOF'
`--severity CRITICAL --ignore-unfixed --exit-code 1`. SBOM: `--format cyclonedx --output`. Lần đầu trivy tải dữ liệu lỗ hổng, mất khoảng một phút.
EOF
read -rd '' WHY <<'EOF'
Chỉ chặn lỗi nặng đã có bản vá, vì chặn cả lỗi chưa có bản vá thì đội phát triển không làm gì được và sẽ tắt luôn cổng kiểm tra.
SBOM là danh sách thành phần. Khi có lỗ hổng mới, chỉ cần quét lại SBOM (`trivy sbom`) để biết ảnh nào dính, không phải build lại.
EOF
setup() {
  only; rm -f /work/sbom.json /work/ssl.txt /work/gate.sh
  cat >/work/app.yaml <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
  namespace: prod
spec:
  selector:
    matchLabels: {app: app}
  template:
    metadata:
      labels: {app: app}
    spec:
      hostNetwork: true
      containers:
      - name: app
        image: registry.k8s.io/pause:3.10
        securityContext:
          privileged: true
        volumeMounts:
        - {name: docker, mountPath: /var/run/docker.sock}
      volumes:
      - name: docker
        hostPath: {path: /var/run/docker.sock}
Y
}
solve() {
trivy image --quiet --format cyclonedx --output /work/sbom.json nginx:1.19-alpine
jq -r '.components[] | select(.name=="libssl1.1") | .version' /work/sbom.json > /work/ssl.txt
cat > /work/gate.sh <<'EOF'
#!/bin/sh
exec trivy image --quiet --severity CRITICAL --ignore-unfixed --exit-code 1 "$1"
EOF
chmod +x /work/gate.sh
/work/gate.sh nginx:1.19-alpine || echo "blocked"
/work/gate.sh registry.k8s.io/pause:3.10
cat > /work/app.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app
  namespace: prod
spec:
  selector:
    matchLabels: {app: app}
  template:
    metadata:
      labels: {app: app}
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 10001
        seccompProfile: {type: RuntimeDefault}
      containers:
      - name: app
        image: registry.k8s.io/pause:3.10
        securityContext:
          allowPrivilegeEscalation: false
          readOnlyRootFilesystem: true
          capabilities: {drop: [ALL]}
EOF
trivy config --severity HIGH,CRITICAL /work/app.yaml
}
gate() { local rc=0; timeout 100 sh /work/gate.sh "$2" >/dev/null 2>&1 || rc=$?; [ "$rc" = "$1" ]; }
check() {
  WAIT=1 want "SBOM đúng định dạng CycloneDX" is CycloneDX jq -r .bomFormat /work/sbom.json
  WAIT=1 want "Phiên bản libssl1.1 đúng" sh -c '[ -s /work/ssl.txt ] && [ "$(cat /work/ssl.txt)" = "$(jq -r ".components[]|select(.name==\"libssl1.1\")|.version" /work/sbom.json)" ]'
  WAIT=1 want "Cổng chặn ảnh nginx cũ" gate 1 nginx:1.19-alpine
  WAIT=1 want "Cổng cho qua ảnh sạch" gate 0 registry.k8s.io/pause:3.10
  WAIT=1 want "Cổng bỏ qua lỗi chưa có bản vá" has 'ignore-unfixed|ignore-status' cat /work/gate.sh
  WAIT=1 want "Manifest không còn lỗi HIGH, CRITICAL" trivy config --quiet --severity HIGH,CRITICAL --exit-code 1 /work/app.yaml
  WAIT=1 want "Vẫn còn container app" has pause:3.10 cat /work/app.yaml
}
