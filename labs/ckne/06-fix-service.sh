DOMAIN=service MINUTES=10
TITLE="Sửa ba Service bị hỏng"
DOC=https://kubernetes.io/docs/tasks/debug/debug-application/debug-service/
read -rd '' TASK <<'EOF'
In the namespace broken, the pod client cannot reach three Services. Each has one cause of its own.

- http://alpha
- http://beta
- http://gamma

Fix them. You may change Services, Deployments and policies, but do not create new Services and do not delete policies.
Write the number of ready endpoints that beta had before the fix into /work/beta.txt
EOF
read -rd '' HINT <<'EOF'
Đi theo thứ tự: DNS, Service có endpoint không (`kubectl get endpointslices`), cổng có đúng không, pod có ready không, có NetworkPolicy chặn không.
EOF
read -rd '' WHY <<'EOF'
alpha: `targetPort` sai, có endpoint nhưng bị từ chối kết nối. beta: readiness probe gọi sai cổng nên không pod nào ready, 0 endpoint. gamma: NetworkPolicy chỉ cho nhãn khác vào, nên gói bị rơi và bị timeout.
"Connection refused" là tới nơi mà không ai nghe. Timeout thường là bị chặn.
EOF
setup() {
  reset_all; new_ns broken; web broken alpha; web broken beta 2; web broken gamma; client broken client 'role: frontend'; rm -f /work/beta.txt
  kubectl -n broken patch svc alpha -p '{"spec":{"ports":[{"name":"http","port":80,"targetPort":8000}]}}'
  kubectl -n broken delete deploy beta; web broken beta 2
  kubectl -n broken patch deploy beta --type=json -p '[{"op":"add","path":"/spec/strategy","value":{"type":"Recreate"}},{"op":"add","path":"/spec/template/spec/containers/0/readinessProbe","value":{"httpGet":{"path":"/","port":9090},"periodSeconds":2}}]'
  apply <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: gamma, namespace: broken}
spec:
  podSelector: {matchLabels: {app: gamma}}
  policyTypes: [Ingress]
  ingress: [{from: [{podSelector: {matchLabels: {role: front-end}}}], ports: [{port: 8080}]}]
Y
  kubectl -n broken rollout status deploy client; sleep 8
}
solve() {
kubectl -n broken get endpointslices
echo 0 > /work/beta.txt
kubectl -n broken patch service alpha -p '{"spec":{"ports":[{"name":"http","port":80,"targetPort":8080}]}}'
kubectl -n broken patch deployment beta --type=json \
  -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/port","value":8080}]'
kubectl -n broken rollout status deployment beta
kubectl -n broken patch networkpolicy gamma --type=json \
  -p '[{"op":"replace","path":"/spec/ingress/0/from/0/podSelector/matchLabels/role","value":"frontend"}]'
}
check() {
  want "alpha trả lời" has '^alpha' from broken client http://alpha
  want "beta trả lời" has '^beta' from broken client http://beta
  want "beta vẫn có readiness probe" has '.' jp '{.spec.template.spec.containers[0].readinessProbe.httpGet.path}' -n broken deploy beta
  want "gamma trả lời" has '^gamma' from broken client http://gamma
  want "Policy gamma vẫn chỉ mở cho một nhóm pod" has "front" jp "{.spec.ingress[0].from[0].podSelector}" -n broken netpol gamma
  want "Số endpoint ready ban đầu của beta" is 0 cat /work/beta.txt
}
