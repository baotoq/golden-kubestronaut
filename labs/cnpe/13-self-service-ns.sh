DOMAIN=platform MINUTES=11
TITLE="Tự động dọn sẵn namespace cho team"
DOC=https://kyverno.io/docs/policy-types/generating-policy/
read -rd '' TASK <<'EOF'
Kyverno 1.20 is installed. Teams create their own namespaces with the label team. The platform must prepare each of these namespaces by itself.

Create the GeneratingPolicy team-namespace:
1. When a namespace with the label team is created, it creates there the ResourceQuota team (pods 20) and the NetworkPolicy default-deny (no ingress for all pods).
2. The ResourceQuota has the label team with the same value as the namespace.
3. If somebody deletes or changes these resources, Kyverno brings them back.
4. Namespaces without the label team get nothing.
5. Kyverno may need more rights. Give them with the ClusterRole kyverno-team-namespace, without a binding of your own.
6. Create the namespace team-green with the label team=green to test it.
EOF
read -rd '' HINT <<'EOF'
Mỗi mục trong `spec.generate` là một `template` với `interpolate: cel` và `value: |`. Chèn giá trị bằng `(( biểu thức ))`. Lọc bằng `matchConditions`.
Quyền cho phần sinh tài nguyên: nhãn `rbac.kyverno.io/aggregate-to-background-controller: "true"`. Giữ đồng bộ: `evaluation.synchronize.enabled`.
EOF
read -rd '' WHY <<'EOF'
Người dùng tự tạo namespace mà vẫn có đủ hàng rào, không phải mở ticket. Đó là self-service có kiểm soát.
Kyverno chỉ có quyền tối thiểu. Muốn sinh loại tài nguyên mới thì cộng quyền bằng ClusterRole có nhãn aggregate, không cần sửa role gốc.
EOF
setup() {
  only kyverno; kubectl delete generatingpolicy team-namespace --ignore-not-found; kubectl delete clusterrole kyverno-team-namespace --ignore-not-found
  kubectl delete ns team-green team-check plain-check --ignore-not-found
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: kyverno-team-namespace
  labels:
    rbac.kyverno.io/aggregate-to-background-controller: "true"
rules:
- apiGroups: [""]
  resources: [resourcequotas]
  verbs: [get, list, watch, create, update, patch, delete]
- apiGroups: [networking.k8s.io]
  resources: [networkpolicies]
  verbs: [get, list, watch, create, update, patch, delete]
---
apiVersion: policies.kyverno.io/v1
kind: GeneratingPolicy
metadata: {name: team-namespace}
spec:
  evaluation:
    synchronize: {enabled: true}
  matchConstraints:
    resourceRules:
    - {apiGroups: [""], apiVersions: [v1], operations: [CREATE], resources: [namespaces]}
  matchConditions:
  - name: has-team
    expression: "has(object.metadata.labels) && 'team' in object.metadata.labels"
  generate:
  - template:
      interpolate: cel
      value: |
        apiVersion: v1
        kind: ResourceQuota
        metadata:
          name: team
          namespace: (( object.metadata.name ))
          labels:
            team: (( object.metadata.labels.team ))
        spec:
          hard:
            pods: "20"
  - template:
      interpolate: cel
      value: |
        apiVersion: networking.k8s.io/v1
        kind: NetworkPolicy
        metadata:
          name: default-deny
          namespace: (( object.metadata.name ))
        spec:
          podSelector: {}
          policyTypes: [Ingress]
EOF
sleep 10
kubectl create -f - <<'EOF'
apiVersion: v1
kind: Namespace
metadata: {name: team-green, labels: {team: green}}
EOF
}
back() { kubectl -n team-green delete quota team --wait >/dev/null; for _ in $(seq 20); do kubectl -n team-green get quota team >/dev/null 2>&1 && return; sleep 1; done; return 1; }
check() {
  want "team-green có quota 20 pod và đúng nhãn" is "20 green" jp '{.spec.hard.pods} {.metadata.labels.team}' -n team-green quota team
  want "team-green chặn mọi traffic vào" is '{"podSelector":{},"policyTypes":["Ingress"]}' jp '{.spec}' -n team-green netpol default-deny
  WAIT=5 want "Xóa quota thì Kyverno tạo lại" back
  kubectl create ns plain-check >/dev/null 2>&1; kubectl create -f - >/dev/null 2>&1 <<<'{"apiVersion":"v1","kind":"Namespace","metadata":{"name":"team-check","labels":{"team":"red"}}}'
  want "Namespace mới khác cũng được chuẩn bị" is red jp '{.metadata.labels.team}' -n team-check quota team
  want "Namespace không có nhãn thì không bị đụng" fails kubectl -n plain-check get quota team
  want "Quyền cộng thêm qua aggregate" is true jp '{.metadata.labels.rbac\.kyverno\.io/aggregate-to-background-controller}' clusterrole kyverno-team-namespace
  kubectl delete ns plain-check team-check --wait=false >/dev/null 2>&1
}
