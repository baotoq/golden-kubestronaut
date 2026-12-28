DOMAIN=install MINUTES=10
TITLE="Nâng cấp Istio kiểu canary bằng revision"
DOC=https://istio.io/latest/docs/setup/upgrade/canary/
read -rd '' TASK <<'EOF'
Istio 1.30 runs in this cluster with revision 1-30. Namespace shop uses the revision tag prod.
(istioctl-old is version 1.30, istioctl is version 1.31.)

1. Install Istio 1.31 next to it, with revision 1-31 and profile minimal.
2. Point the revision tag prod to 1-31.
3. Move the workloads in shop to the new control plane. Do not change the label of the namespace.
4. Remove the control plane 1-30.
EOF
read -rd '' HINT <<'EOF'
Xem tag: `istioctl tag list`. Lệnh đổi tag cần thêm `--overwrite`.
Đổi tag xong pod vẫn dùng sidecar cũ cho tới khi được tạo lại.
EOF
read -rd '' WHY <<'EOF'
Namespace dùng tag `prod` nên không phải sửa nhãn khi nâng cấp, chỉ đổi tag trỏ sang revision mới.
Hai istiod chạy song song, nên quay lại bản cũ chỉ cần đổi tag về và restart. Chỉ gỡ bản cũ khi không còn proxy nào nối vào nó.
EOF
setup() {
  no_istio
  istioctl-old install -y --revision=1-30 --set profile=minimal --set values.pilot.resources.requests.memory=128Mi --set values.pilot.resources.requests.cpu=50m
  istioctl-old tag set prod --revision=1-30 --overwrite
  plain_ns shop; kubectl label ns shop istio.io/rev=prod; web shop cart v1; ready shop
}
solve() {
istioctl install -y --revision=1-31 --set profile=minimal
istioctl tag set prod --revision=1-31 --overwrite
kubectl -n shop rollout restart deployment cart-v1
kubectl -n shop rollout status deployment cart-v1
istioctl uninstall -y --revision=1-30
}
imgs() { jp '{range .items[*]}{.spec.initContainers[*].image} {.spec.containers[*].image}{"\n"}{end}' -n shop pod; }
check() {
  want "istiod 1-31 đang chạy bản 1.31" has ':1\.31' jp '{.items[*].spec.template.spec.containers[*].image}' -n istio-system deploy -l istio.io/rev=1-31
  want "Tag prod trỏ tới 1-31" has 'prod +1-31' istioctl tag list
  want "Namespace shop vẫn dùng nhãn prod" is prod jp '{.metadata.labels.istio\.io/rev}' ns shop
  want "Sidecar trong shop là bản 1.31" has 'proxyv2:1\.31' imgs
  want "Không còn sidecar 1.30" hasnt 'proxyv2:1\.30' imgs
  want "Đã gỡ istiod 1-30" hasnt 'istiod-1-30' kubectl -n istio-system get deploy -o name
}
