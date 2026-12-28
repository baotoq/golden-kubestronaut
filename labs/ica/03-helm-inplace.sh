DOMAIN=install MINUTES=9
TITLE="Cài và nâng cấp tại chỗ bằng Helm"
DOC=https://istio.io/latest/docs/setup/upgrade/helm/
read -rd '' TASK <<'EOF'
Istio 1.30 was installed in istio-system with Helm (releases istio-base and istiod).
The Helm repository istio is https://blob.istio.io/istio-release/charts

1. Upgrade both releases in place to version 1.31.6. Keep the values that are already set.
2. During the upgrade, also set the pilot trace sampling (meshConfig.defaultConfig.tracing.sampling) to 50.
3. Install the chart istio/gateway, version 1.31.6, as release edge in the new namespace edge.
4. Make the workload in shop use the new proxy version.
EOF
read -rd '' HINT <<'EOF'
Nâng `istio-base` trước (chứa CRD), rồi tới `istiod`.
Giữ giá trị cũ bằng `--reset-then-reuse-values`.
EOF
read -rd '' WHY <<'EOF'
Thứ tự luôn là base (CRD), istiod, rồi gateway và workload. Nâng tại chỗ thay luôn control plane nên rủi ro hơn canary.
`helm upgrade` có `--set` mà không có cờ giữ giá trị thì giá trị cũ bị bỏ. `--reset-then-reuse-values` lấy mặc định của chart mới rồi đắp giá trị cũ lên.
EOF
setup() {
  no_istio; kubectl delete ns edge --ignore-not-found
  helm repo add istio https://blob.istio.io/istio-release/charts --force-update; helm repo update istio
  helm install istio-base istio/base -n istio-system --version $OLD --create-namespace --wait
  helm install istiod istio/istiod -n istio-system --version $OLD --set meshConfig.accessLogFile=/dev/stdout --set pilot.resources.requests.memory=128Mi --set pilot.resources.requests.cpu=50m --wait
  mesh_ns shop; web shop cart v1; ready shop
}
solve() {
helm repo update istio
helm upgrade istio-base istio/base -n istio-system --version 1.31.6 --reset-then-reuse-values
helm upgrade istiod istio/istiod -n istio-system --version 1.31.6 --reset-then-reuse-values \
  --set meshConfig.defaultConfig.tracing.sampling=50 --wait
helm install edge istio/gateway -n edge --create-namespace --version 1.31.6 --wait
kubectl -n shop rollout restart deployment cart-v1
kubectl -n shop rollout status deployment cart-v1
}
check() {
  want "Chart istio-base là 1.31.6" has 'base-1\.31\.6' helm ls -n istio-system
  want "Chart istiod là 1.31.6" has 'istiod-1\.31\.6' helm ls -n istio-system
  want "Giữ được access log đã đặt trước" has 'accessLogFile: /dev/stdout' jp '{.data.mesh}' -n istio-system cm istio
  want "Trace sampling là 50" has 'sampling: 50' jp '{.data.mesh}' -n istio-system cm istio
  want "Gateway edge đang chạy bản 1.31" has 'proxyv2:1\.31' jp '{.items[*].spec.containers[*].image}' -n edge pod --field-selector=status.phase=Running
  want "Workload trong shop dùng proxy 1.31" has 'proxyv2:1\.31' jp '{.items[*].spec.initContainers[*].image} {.items[*].spec.containers[*].image}' -n shop pod
}
