# Phòng lab ICA: kind + Istio 1.31 (đúng bản trong đề thi, xem 28/12/2026).
OLD=1.30.10 NEW=1.31.6

env_up() {
  kind_up ica "$root/env/kind.yaml"
  kubectl taint node ica-control-plane node-role.kubernetes.io/control-plane- 2>/dev/null
  metallb_up
  kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1 ||
    kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.1/standard-install.yaml
  need_istio
}
env_down() { kind delete cluster --name ica; }

no_istio() {
  kubectl get ns -l gk-lab -o name | xargs -r kubectl delete --wait --timeout=120s
  helm ls -n istio-system -q 2>/dev/null | xargs -r helm uninstall -n istio-system --wait
  istioctl uninstall --purge -y
  kubectl delete ns istio-system --ignore-not-found --wait --timeout=120s
  kubectl get crd -o name | grep 'istio.io' | xargs -r kubectl delete
  kubectl delete mutatingwebhookconfiguration -l app=sidecar-injector --ignore-not-found
}
# need_istio: Istio sạch, đúng một cấu hình chuẩn. Bài cài đặt sẽ phá cấu hình này nên bài sau dựng lại.
need_istio() {
  local mark; mark=$(kubectl get ns istio-system -o jsonpath='{.metadata.labels.gk-lab-istio}' 2>/dev/null)
  if [ "$mark" != standard ]; then
    no_istio
    cat >/tmp/istio.yaml <<Y
apiVersion: install.istio.io/v1alpha1
kind: IstioOperator
spec:
  profile: default
  meshConfig: {accessLogFile: /dev/stdout}
  components:
    egressGateways: [{name: istio-egressgateway, enabled: true}]
  values:
    pilot: {autoscaleEnabled: false, resources: {requests: {cpu: 50m, memory: 128Mi}}}
    gateways:
      istio-ingressgateway: {autoscaleEnabled: false, resources: {requests: {cpu: 20m, memory: 64Mi}}}
      istio-egressgateway: {autoscaleEnabled: false, resources: {requests: {cpu: 20m, memory: 64Mi}}}
    global: {proxy: {resources: {requests: {cpu: 10m, memory: 48Mi}}}}
Y
    istioctl install -y -f /tmp/istio.yaml
    kubectl label ns istio-system gk-lab-istio=standard --overwrite
  fi
  kubectl -n istio-system scale deploy istiod --replicas=1
  local k
  for k in gateways.networking.istio.io virtualservices destinationrules serviceentries envoyfilters sidecars.networking.istio.io peerauthentications requestauthentications authorizationpolicies.security.istio.io telemetries; do
    kubectl -n istio-system delete "$k" --all
  done
  kubectl -n istio-system get secret -o name | grep '/lab-' | xargs -r kubectl -n istio-system delete
  kubectl -n istio-system rollout status deploy --timeout=180s
}
# mesh_ns <ns...>: namespace mới, đã bật sidecar. plain_ns: không bật.
plain_ns() { fresh_ns "$@"; kubectl label ns "$@" gk-lab=1; }
mesh_ns() { plain_ns "$@"; kubectl label ns "$@" istio-injection=enabled; }
other_labs_off() { kubectl get ns -l gk-lab -o name | xargs -r kubectl delete --wait --timeout=120s; }

# web <ns> <tên> <version> [số pod]: app trả về "<tên> <version>"
web() {
  apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $2-$3, namespace: $1, labels: {app: $2, version: $3}}
spec:
  replicas: ${4:-1}
  selector: {matchLabels: {app: $2, version: $3}}
  template:
    metadata: {labels: {app: $2, version: $3}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - {name: web, image: hashicorp/http-echo:1.0.0, args: ["-text=$2 $3", "-listen=:8080"], ports: [{containerPort: 8080}]}
---
apiVersion: v1
kind: Service
metadata: {name: $2, namespace: $1, labels: {app: $2}}
spec: {selector: {app: $2}, ports: [{name: http, port: 80, targetPort: 8080}]}
Y
}
# bin <ns>: httpbin, có /status, /delay, /headers
bin() {
  apply <<Y
apiVersion: v1
kind: ServiceAccount
metadata: {name: httpbin, namespace: $1}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: httpbin, namespace: $1}
spec:
  replicas: ${2:-1}
  selector: {matchLabels: {app: httpbin}}
  template:
    metadata: {labels: {app: httpbin, version: v1}}
    spec:
      serviceAccountName: httpbin
      terminationGracePeriodSeconds: 1
      containers: [{name: httpbin, image: mccutchen/go-httpbin:2.26.0, ports: [{containerPort: 8080}]}]
---
apiVersion: v1
kind: Service
metadata: {name: httpbin, namespace: $1, labels: {app: httpbin}}
spec: {selector: {app: httpbin}, ports: [{name: http, port: 8000, targetPort: 8080}]}
Y
}
# client <ns> [tên]: pod có curl, chạy bằng service account cùng tên
client() {
  local n=${2:-client}
  apply <<Y
apiVersion: v1
kind: ServiceAccount
metadata: {name: $n, namespace: $1}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: $n, namespace: $1}
spec:
  selector: {matchLabels: {app: $n}}
  template:
    metadata: {labels: {app: $n}}
    spec:
      serviceAccountName: $n
      terminationGracePeriodSeconds: 1
      containers: [{name: curl, image: curlimages/curl:8.24.0, command: [sleep, infinity]}]
Y
}
from() { kubectl -n "$1" exec "deploy/$2" -c curl -- curl -s -m 8 "${@:3}"; }        # from <ns> <client> <curl args>
fcode() { from "$1" "$2" -o /dev/null -w '%{http_code}' "${@:3}"; }
GW() { kubectl -n istio-system get svc istio-ingressgateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}'; }
# many <n> <lệnh...>: chạy n lần, gộp kết quả
many() { local n=$1 i; shift; for ((i = 0; i < n; i++)); do "$@"; echo; done; }
