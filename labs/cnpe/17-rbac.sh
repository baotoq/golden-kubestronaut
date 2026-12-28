DOMAIN=security MINUTES=9
TITLE="Quyền vừa đủ cho pipeline và cho team"
DOC=https://kubernetes.io/docs/reference/access-authn-authz/rbac/
read -rd '' TASK <<'EOF'
In the namespace apps, the ServiceAccount deployer is used by a CI pipeline. It has far too many rights.

1. Find where the rights come from and remove them.
2. deployer may get, list, watch, create, update and patch Deployments in apps, and get and list pods there. Nothing else: no Secrets, no other namespace.
3. deployer may read the logs of pods in apps, and may update only the one ConfigMap release-info.
4. The group team-apps gets read access to apps with a built-in role. This role must not show Secrets.
5. Write a token for deployer that is valid for 1 hour into /work/token
EOF
read -rd '' HINT <<'EOF'
Tìm binding: `kubectl get clusterrolebindings,rolebindings -A -o wide | grep deployer`. Log là `pods/log`. Giới hạn một đối tượng: `resourceNames`.
EOF
read -rd '' WHY <<'EOF'
RBAC chỉ có cộng, không có trừ. Muốn bớt quyền phải tìm và xóa đúng binding đang cho quyền.
`resourceNames` không dùng được với create, vì lúc xin quyền tên chưa có. Token ngắn hạn an toàn hơn Secret token cũ vốn không hết hạn.
EOF
setup() {
  only; new_ns apps; kubectl -n apps create sa deployer; kubectl -n apps create cm release-info --from-literal=version=1; kubectl -n apps create cm other --from-literal=a=b
  kubectl delete clusterrolebinding ci-legacy --ignore-not-found; rm -f /work/token
  kubectl create clusterrolebinding ci-legacy --clusterrole=cluster-admin --group=system:serviceaccounts:apps
  kubectl -n apps create rolebinding legacy-edit --clusterrole=edit --serviceaccount=apps:deployer
}
solve() {
kubectl auth can-i --list --as=system:serviceaccount:apps:deployer -n apps | head -5
kubectl get clusterrolebindings,rolebindings -A -o wide | grep -E 'deployer|serviceaccounts:apps'
kubectl delete clusterrolebinding ci-legacy
kubectl -n apps delete rolebinding legacy-edit
kubectl apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: deployer, namespace: apps}
rules:
- apiGroups: [apps]
  resources: [deployments]
  verbs: [get, list, watch, create, update, patch]
- apiGroups: [""]
  resources: [pods]
  verbs: [get, list]
- apiGroups: [""]
  resources: [pods/log]
  verbs: [get]
- apiGroups: [""]
  resources: [configmaps]
  resourceNames: [release-info]
  verbs: [get, update]
EOF
kubectl -n apps create rolebinding deployer --role=deployer --serviceaccount=apps:deployer
kubectl -n apps create rolebinding team-view --clusterrole=view --group=team-apps
kubectl -n apps create token deployer --duration=1h > /work/token
}
sa() { kubectl auth can-i --as=system:serviceaccount:apps:deployer --as-group=system:serviceaccounts --as-group=system:serviceaccounts:apps --as-group=system:authenticated "$@"; }
all_ok() { local v; for v in get list watch create update patch; do sa "$v" deployments.apps -n apps || return; done; sa get pods -n apps && sa list pods -n apps && sa get pods/log -n apps && sa update configmap/release-info -n apps; }
none_ok() { ! sa get secrets -n apps && ! sa delete deployments.apps -n apps && ! sa update configmap/other -n apps && ! sa create pods -n apps && ! sa create pods/exec -n apps && ! sa get deployments.apps -n default && ! sa get nodes; }
team() { kubectl auth can-i --as=someone --as-group=team-apps "$@"; }
team_ok() { team get deployments.apps -n apps && team get configmaps -n apps && ! team get secrets -n apps && ! team delete pods -n apps && ! team get pods -n default; }
tok() { local e; e=$(cut -d. -f2 /work/token | tr '_-' '/+' | sed 's/$/===/' | base64 -d 2>/dev/null | jq -r '"\(.sub) \(.exp - .iat)"' 2>/dev/null); [ "$e" = "system:serviceaccount:apps:deployer 3600" ]; }
check() {
  WAIT=5 want "deployer làm được đủ việc cần" all_ok
  WAIT=5 want "deployer không làm được việc khác" none_ok
  WAIT=5 want "Nhóm team-apps chỉ đọc, không thấy Secret" team_ok
  WAIT=5 want "Token 1 giờ của deployer" tok
}
