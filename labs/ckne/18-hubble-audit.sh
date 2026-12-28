DOMAIN=observability MINUTES=8
TITLE="Kiểm tra traffic bằng Hubble"
DOC=https://docs.cilium.io/en/stable/observability/hubble/hubble-cli/
read -rd '' TASK <<'EOF'
Somebody tries to reach the database db in the namespace bank and is blocked by a policy. Use Hubble (relay: cilium hubble port-forward, then the hubble command).

1. Write <namespace>/<pod name> of the blocked client into /work/blocked.txt
2. Save the last 20 dropped flows to the namespace bank in JSON format, one flow per line, in /work/drops.json
3. The blocked client is legitimate. Change the policy db so that pods app=report in the namespace of that client can reach db on port 8080. All others stay blocked.
EOF
read -rd '' HINT <<'EOF'
`cilium hubble port-forward &` rồi `hubble observe --verdict DROPPED --to-namespace bank`. JSON: `-o json`.
EOF
read -rd '' WHY <<'EOF'
Hubble nhìn thấy từng luồng kèm danh tính pod, nên trả lời được "ai bị chặn, vì policy nào" mà không cần bắt gói.
Lọc theo verdict trước, rồi mới lọc theo nơi đến. `-o json` là định dạng để lưu làm bằng chứng kiểm toán.
EOF
setup() {
  reset_all; new_ns bank ops office; web bank db; client bank app; client ops report; client office report; rm -f /work/blocked.txt /work/drops.json
  apply <<'Y'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: db, namespace: bank}
spec: {podSelector: {matchLabels: {app: db}}, policyTypes: [Ingress], ingress: [{from: [{podSelector: {matchLabels: {app: app}}}], ports: [{port: 8080}]}]}
Y
  kubectl -n ops patch deploy report --type=json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/command","value":["sh","-c","while true; do curl -s -m 1 -o /dev/null http://db.bank; sleep 1; done"]}]'
  ready bank; ready ops; ready office; sleep 5
}
solve() {
cilium hubble port-forward &
sleep 4
hubble observe --verdict DROPPED --to-namespace bank --last 20
hubble observe --verdict DROPPED --to-namespace bank --last 20 -o json > /work/drops.json
jq -r '.flow | .source.namespace + "/" + .source.pod_name' /work/drops.json | sort | uniq -c | sort -rn | awk 'NR==1 {print $2}' > /work/blocked.txt
kill %1
kubectl -n bank patch networkpolicy db --type=json -p '[{"op":"add","path":"/spec/ingress/0/from/-","value":{
  "namespaceSelector":{"matchLabels":{"kubernetes.io/metadata.name":"ops"}},
  "podSelector":{"matchLabels":{"app":"report"}}}}]'
}
q() { sh_in "$1" "$2" curl -s -o /dev/null -m 2 -w '%{http_code}' http://db.bank; }
check() {
  want "Đúng pod bị chặn" has '^ops/report-' cat /work/blocked.txt
  want "drops.json có các luồng bị rơi" has 'DROPPED' sh -c 'jq -r .flow.verdict /work/drops.json'
  want "ops/report gọi được db" is 200 q ops report
  want "office/report vẫn bị chặn" is 000 q office report
  want "bank/app vẫn gọi được" is 200 q bank app
}
