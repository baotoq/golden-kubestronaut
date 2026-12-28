DOMAIN=observability MINUTES=11
TITLE="Xử lý sự cố sau một lần phát hành"
DOC=https://kubernetes.io/docs/tasks/debug/debug-application/
read -rd '' TASK <<'EOF'
In the namespace live, users report errors at the Service front since the last release. front calls cart, pay and stock.

1. Find the service that makes the errors. Write its name into /work/cause.txt
2. Take this service back to its last good revision. Do not write a new image or configuration by hand.
3. The bad release went live because the readiness probe does not test the real path. Change the probe of this service to the path /work, and make sure that no old pod stops before a new pod is ready.
4. Another service was restarted many times. Find it, write the reason of its last termination into /work/reason.txt and fix it: it needs 96Mi memory.
EOF
read -rd '' HINT <<'EOF'
Đọc log của front trước. `kubectl rollout history deploy/X --revision=N`, `kubectl rollout undo`. Lý do dừng: `lastState.terminated.reason` của container.
Không pod cũ nào dừng sớm: `maxUnavailable: 0`.
EOF
read -rd '' WHY <<'EOF'
Lúc có sự cố, việc đầu tiên là dừng thiệt hại: quay lại bản tốt gần nhất. Tìm nguyên nhân sâu thì làm sau.
Readiness probe chỉ hỏi "tiến trình còn sống" thì bản lỗi vẫn nhận traffic. Probe đúng đường và `maxUnavailable: 0` thì bản lỗi bị kẹt lại, người dùng không thấy gì.
EOF
setup() {
  only; new_ns live; rm -f /work/cause.txt /work/reason.txt
  apply <<'Y'
apiVersion: v1
kind: ConfigMap
metadata: {name: app, namespace: live}
data:
  app.py: |
    import http.server, os, sys, urllib.request
    NAME, MODE = os.environ["NAME"], os.environ.get("MODE", "ok")
    CALLS = [c for c in os.environ.get("CALLS", "").split(",") if c]
    if NAME == "stock": CACHE = b"x" * 50_000_000
    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            code, out = 200, NAME
            if self.path == "/work":
                if MODE != "ok": code = 500; print("ERROR payment key is missing", flush=True)
                for c in CALLS:
                    try: urllib.request.urlopen(f"http://{c}/work", timeout=2).read()
                    except Exception as e: code = 502; print(f"ERROR call to {c}: {e}", flush=True)
            self.send_response(code); self.end_headers(); self.wfile.write(out.encode())
        def log_message(self, *a): pass
    http.server.ThreadingHTTPServer(("", 8080), H).serve_forever()
Y
  local s n c m; for s in front:cart,pay,stock:128Mi cart::128Mi pay::128Mi stock::40Mi; do IFS=: read -r n c m <<<"$s"; apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $n, namespace: live}
spec:
  replicas: 2
  selector: {matchLabels: {app: $n}}
  template:
    metadata: {labels: {app: $n}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: app
        image: python:3.14-alpine
        command: [python, /app/app.py]
        env: [{name: NAME, value: $n}, {name: CALLS, value: "$c"}, {name: MODE, value: ok}]
        resources: {limits: {memory: $m}}
        readinessProbe: {httpGet: {path: /, port: 8080}, periodSeconds: 2}
        volumeMounts: [{name: app, mountPath: /app}]
      volumes: [{name: app, configMap: {name: app}}]
---
apiVersion: v1
kind: Service
metadata: {name: $n, namespace: live}
spec: {selector: {app: $n}, ports: [{port: 80, targetPort: 8080}]}
Y
  done
  kubectl -n live rollout status deploy front cart pay --timeout=120s
  kubectl -n live set env deploy/pay MODE=v2; kubectl -n live rollout status deploy pay --timeout=60s
  apply <<'Y'
apiVersion: v1
kind: Pod
metadata: {name: client, namespace: live}
spec: {terminationGracePeriodSeconds: 1, containers: [{name: c, image: curlimages/curl:8.24.0, command: [sh, -c, "while true; do curl -so /dev/null http://front/work; sleep 1; done"]}]}
Y
  kubectl -n live wait --for=condition=Ready pod/client --timeout=60s
}
solve() {
kubectl -n live logs deploy/front --tail=5
kubectl -n live logs deploy/pay --tail=3
echo pay > /work/cause.txt
kubectl -n live rollout history deployment pay
kubectl -n live rollout undo deployment pay
kubectl -n live patch deployment pay --type=json -p '[
  {"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/work"},
  {"op":"replace","path":"/spec/strategy/rollingUpdate/maxUnavailable","value":0}]'
kubectl -n live get pods
kubectl -n live get pods -l app=stock -o jsonpath='{.items[0].status.containerStatuses[0].lastState.terminated.reason}' | tee /work/reason.txt
kubectl -n live set resources deployment stock --limits=memory=96Mi
kubectl -n live rollout status deployment stock pay
}
bad_release() { # phát hành lại bản lỗi: người dùng không được thấy lỗi
  kubectl -n live set env deploy/pay MODE=v2 >/dev/null; sleep 12
  local r=1; [ "$(kubectl -n live exec client -- curl -s -o /dev/null -w '%{http_code}' http://pay/work)" = 200 ] && r=0
  kubectl -n live rollout undo deploy/pay >/dev/null; return $r
}
check() {
  want "Tìm đúng service gây lỗi" is pay cat /work/cause.txt
  want "pay chạy bản tốt" is ok jp '{.spec.template.spec.containers[0].env[?(@.name=="MODE")].value}' -n live deploy pay
  want "Tìm đúng lý do restart" has '^OOMKilled' cat /work/reason.txt
  want "stock có 96Mi và chạy ổn" is "96Mi 2" jp '{.spec.template.spec.containers[0].resources.limits.memory} {.status.readyReplicas}' -n live deploy stock
  want "front trả 200" is 200 kubectl -n live exec client -- curl -s -o /dev/null -w '%{http_code}' http://front/work
  want "Probe gọi /work, không cho pod cũ dừng sớm" is "/work 0" jp '{.spec.template.spec.containers[0].readinessProbe.httpGet.path} {.spec.strategy.rollingUpdate.maxUnavailable}' -n live deploy pay
  if [ "$FAILED" = 0 ]; then WAIT=0 want "Phát hành lại bản lỗi thì người dùng không bị ảnh hưởng" bad_release; fi
}
