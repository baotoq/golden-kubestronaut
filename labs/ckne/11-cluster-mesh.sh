DOMAIN=traffic MINUTES=14
TITLE="Nối hai cụm: Service dùng chung"
DOC=https://docs.cilium.io/en/stable/network/clustermesh/setup/
read -rd '' TASK <<'EOF'
There are two clusters with Cilium: kubectl contexts kind-ckne (cluster id 1) and kind-west (cluster id 2). They share one Cilium CA. The namespace mesh with the Service catalog runs in both. In kind-ckne its Deployment is broken and has 0 replicas.

1. Connect the clusters with Cilium Cluster Mesh. Use NodePort for the control plane Service.
2. Make the Service catalog global, so that the pod client in kind-ckne gets answers from kind-west.
3. When a local copy of catalog runs, clients must prefer the local one. Then scale catalog in kind-ckne to 1.

The cilium command takes --context.
EOF
read -rd '' HINT <<'EOF'
`cilium clustermesh enable`, rồi `status --wait`, rồi `connect --destination-context`.
Annotation của Service: `service.cilium.io/global` và `service.cilium.io/affinity`. Đặt ở cả hai cụm.
EOF
read -rd '' WHY <<'EOF'
Hai cụm phải khác tên, khác id, dải pod không trùng, và cùng tin một CA. Thiếu một điều là không nối được.
Service được gộp khi trùng tên và namespace ở hai cụm. `affinity: local` ưu tiên bản trong cụm, hết bản khỏe mới sang cụm kia.
EOF
setup() {
  reset_all; cilium_changed
  kind_up west "$root/env/kind-west.yaml"
  kubectl create ns mesh --dry-run=client -o yaml | kubectl apply -f -
  kubectl --kubeconfig /work/ckne.kubeconfig -n kube-system get secret cilium-ca -o yaml | yq 'del(.metadata.uid,.metadata.resourceVersion,.metadata.creationTimestamp)' | kubectl apply -f -
  cilium_values west 2 10.20.0.0/16 | yq '.gatewayAPI.enabled=false | .hubble.relay.enabled=false' | helm upgrade --install cilium cilium/cilium --version $CILIUM -n kube-system -f -
  kubectl -n kube-system rollout status ds/cilium --timeout=300s
  web mesh catalog 1 "catalog west"; ready mesh
  KUBECONFIG=/work/ckne.kubeconfig:/work/west.kubeconfig kubectl config view --flatten >/work/both.kubeconfig
  kubectl --kubeconfig /work/both.kubeconfig config use-context kind-ckne; use both
  new_ns mesh; web mesh catalog 0 "catalog ckne"; client mesh; ready mesh
}
solve() {
cilium clustermesh enable --context kind-ckne --service-type NodePort
cilium clustermesh enable --context kind-west --service-type NodePort
cilium clustermesh status --context kind-ckne --wait
cilium clustermesh status --context kind-west --wait
cilium clustermesh connect --context kind-ckne --destination-context kind-west
cilium clustermesh status --context kind-ckne --wait
for c in kind-ckne kind-west; do
  kubectl --context $c -n mesh annotate service catalog service.cilium.io/global=true service.cilium.io/affinity=local --overwrite
done
kubectl -n mesh exec deploy/client -- curl -s --retry 10 --retry-all-errors -m 5 http://catalog
kubectl -n mesh scale deployment catalog --replicas=1
kubectl -n mesh rollout status deployment catalog
}
locals() { ! many 10 from mesh client http://catalog | grep -v '^$' | grep -qv 'catalog ckne'; }
remote() {
  local r; kubectl -n mesh scale deploy catalog --replicas=0 >/dev/null; kubectl -n mesh wait --for=delete pod -l app=catalog --timeout=30s >/dev/null
  sleep 2; from mesh client --retry 5 --retry-all-errors http://catalog | grep -q 'catalog west'; r=$?
  kubectl -n mesh scale deploy catalog --replicas=1 >/dev/null; kubectl -n mesh rollout status deploy catalog >/dev/null; return $r
}
check() {
  want "Cụm ckne đã nối với west" has '1/1 .*(remote clusters|configured)' kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg status
  want "Service là global ở cả hai cụm" is "true true" sh -c 'for c in kind-ckne kind-west; do kubectl --context $c -n mesh get svc catalog -o jsonpath="{.metadata.annotations.service\.cilium\.io/global}"; [ $c = kind-ckne ] && printf " "; done'
  want "Có bản trong cụm thì chỉ dùng bản đó" locals
  WAIT=1 want "Bản trong cụm chết thì sang west" remote
}
