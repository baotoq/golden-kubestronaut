DOMAIN=install MINUTES=8
TITLE="Cài Istio bằng istioctl, có tùy chỉnh"
DOC=https://istio.io/latest/docs/setup/additional-setup/customize-installation/
read -rd '' TASK <<'EOF'
Istio is not installed in this cluster. Use istioctl to install it with these settings:

- profile default
- an egress gateway named istio-egressgateway is enabled
- access logs of all proxies go to /dev/stdout
- workloads can reach only external services that are in the registry

Save your IstioOperator file as /work/istio.yaml.
Then enable automatic sidecar injection for the namespace shop, and make sure the running app in shop has a sidecar.
EOF
read -rd '' HINT <<'EOF'
Hai phần nằm ở `meshConfig` (accessLogFile, outboundTrafficPolicy), một phần ở `components.egressGateways`.
Pod đang chạy sẽ không tự có sidecar. Phải tạo lại pod.
EOF
read -rd '' WHY <<'EOF'
Sidecar chỉ được gắn lúc pod được tạo, nên dán nhãn namespace xong phải `rollout restart`.
REGISTRY_ONLY chặn mọi địa chỉ ngoài mesh chưa khai bằng ServiceEntry. Mặc định là ALLOW_ANY.
EOF
setup() { no_istio; plain_ns shop; web shop cart v1; ready shop; rm -f /work/istio.yaml; }
solve() {
cat > /work/istio.yaml <<'EOF'
apiVersion: install.istio.io/v1alpha1
kind: IstioOperator
spec:
  profile: default
  meshConfig:
    accessLogFile: /dev/stdout
    outboundTrafficPolicy:
      mode: REGISTRY_ONLY
  components:
    egressGateways:
    - name: istio-egressgateway
      enabled: true
EOF
istioctl install -y -f /work/istio.yaml
kubectl label namespace shop istio-injection=enabled
kubectl -n shop rollout restart deployment cart-v1
kubectl -n shop rollout status deployment cart-v1
}
check() {
  want "/work/istio.yaml là file IstioOperator" is IstioOperator yq .kind /work/istio.yaml
  want "istiod đang chạy" kubectl -n istio-system rollout status deploy/istiod --timeout=3s
  want "Có egress gateway" kubectl -n istio-system rollout status deploy/istio-egressgateway --timeout=3s
  want "Access log ra /dev/stdout" has 'accessLogFile: /dev/stdout' jp '{.data.mesh}' -n istio-system cm istio
  want "Chỉ ra được dịch vụ đã khai" has 'mode: REGISTRY_ONLY' jp '{.data.mesh}' -n istio-system cm istio
  want "Pod trong shop có sidecar" has istio-proxy jp '{.items[*].spec.initContainers[*].name} {.items[*].spec.containers[*].name}' -n shop pod --field-selector=status.phase=Running
}
