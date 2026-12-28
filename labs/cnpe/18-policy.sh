DOMAIN=security MINUTES=11
TITLE="Luật bắt buộc với Kyverno và báo cáo vi phạm"
DOC=https://kyverno.io/docs/policy-types/validating-policy/
read -rd '' TASK <<'EOF'
Kyverno 1.20 is installed. In the namespace prod some old Deployments already run.

1. Create the ValidatingPolicy image-rules for Deployments. It rejects a Deployment when a container has no tag or the tag latest, or when an image does not come from registry.k8s.io/. It gives a clear message for each rule.
2. The policy works only in namespaces with the label env=prod. (The namespace prod has it.)
3. Create the ValidatingPolicy need-owner: a Deployment without the label owner is allowed but reported (audit).
4. Both policies also check the resources that already exist. Write the names of the Deployments in prod that break image-rules into /work/bad.txt (one per line). Use the policy reports.
EOF
read -rd '' HINT <<'EOF'
`validationActions: [Deny]` hoặc `[Audit]`. Lọc namespace bằng `matchConstraints.namespaceSelector`. Quét đồ cũ: `evaluation.background.enabled`.
Báo cáo: `kubectl -n prod get policyreport -o yaml`, mục `results` và `scope`.
EOF
read -rd '' WHY <<'EOF'
Bật Audit trước, xem báo cáo, báo các team sửa, rồi mới chuyển sang Deny. Bật Deny ngay thì đồ cũ vẫn chạy nhưng lần cập nhật tới sẽ bị chặn bất ngờ.
Admission chỉ xét lúc tạo hoặc sửa. Quét nền (background) mới tìm được vi phạm có từ trước.
EOF
setup() {
  only kyverno; kubectl delete validatingpolicy image-rules need-owner --ignore-not-found; new_ns prod sandbox; kubectl label ns prod env=prod; rm -f /work/bad.txt
  kubectl -n prod create deploy api --image=registry.k8s.io/pause:3.10; kubectl -n prod create deploy web --image=registry.k8s.io/pause:latest; kubectl -n prod create deploy job --image=docker.io/library/busybox:1.37 -- sleep infinity
  kubectl -n prod label deploy api owner=red
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata: {name: image-rules}
spec:
  validationActions: [Deny]
  evaluation:
    background: {enabled: true}
  matchConstraints:
    namespaceSelector:
      matchLabels: {env: prod}
    resourceRules:
    - {apiGroups: [apps], apiVersions: [v1], operations: [CREATE, UPDATE], resources: [deployments]}
  variables:
  - name: containers
    expression: object.spec.template.spec.containers + object.spec.template.spec.?initContainers.orValue([])
  validations:
  - expression: "variables.containers.all(c, c.image.matches(':[^/]+$') && !c.image.endsWith(':latest'))"
    message: Every image needs a fixed tag, not latest.
  - expression: "variables.containers.all(c, c.image.startsWith('registry.k8s.io/'))"
    message: Images must come from registry.k8s.io.
---
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata: {name: need-owner}
spec:
  validationActions: [Audit]
  evaluation:
    background: {enabled: true}
  matchConstraints:
    resourceRules:
    - {apiGroups: [apps], apiVersions: [v1], operations: [CREATE, UPDATE], resources: [deployments]}
  validations:
  - expression: "'owner' in object.metadata.?labels.orValue({})"
    message: The label owner is missing.
EOF
bad() { kubectl -n prod get policyreport -o json | jq -r '.items[] | select(.scope.kind=="Deployment") | select(any(.results[]?; .policy=="image-rules" and .result=="fail")) | .scope.name' | sort -u; }
until [ "$(bad | wc -l)" = 2 ]; do sleep 5; done
bad | tee /work/bad.txt
}
mk() { kubectl -n "$1" create deploy t-"$RANDOM" --image="$2" --dry-run=server; }
rep() { kubectl -n prod get policyreport -o json | jq -r '.items[] | .scope.name as $n | .results[]? | "\(.policy) \($n) \(.result)"'; }
check() {
  WAIT=15 want "Ảnh hợp lệ được nhận" mk prod registry.k8s.io/pause:3.10
  WAIT=5 want "Tag latest bị chặn" has 'denied|blocked' mk prod registry.k8s.io/pause:latest
  WAIT=2 want "Không có tag bị chặn" has 'denied|blocked' mk prod registry.k8s.io/pause
  WAIT=2 want "Registry khác bị chặn" has 'denied|blocked' mk prod nginx:1.29
  WAIT=2 want "Namespace không có nhãn env=prod thì không bị ảnh hưởng" mk sandbox nginx:latest
  want "need-owner chỉ báo cáo" is '["Audit"]' jp '{.spec.validationActions}' validatingpolicy need-owner
  WAIT=60 want "Báo cáo có web thiếu owner, api thì đạt" sh -c "$(declare -f rep); r=\$(rep); echo \"\$r\" | grep -q 'need-owner web fail' && echo \"\$r\" | grep -q 'need-owner api pass'"
  want "Danh sách vi phạm đúng" is "job web" sh -c 'sort /work/bad.txt | xargs'
}
