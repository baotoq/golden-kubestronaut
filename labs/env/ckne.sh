# Phòng lab CKNE: kind 3 node, Cilium thay kube-proxy, có Gateway API, Hubble, egress gateway.
CILIUM=1.20.6 ISTIO=1.31.6
CURL=curlimages/curl:8.24.0 SHOOT=nicolaka/netshoot:v0.17

env_up() {
  kind_up ckne "$root/env/kind-ckne.yaml"
  need_cilium
  kubectl -n kube-system get deploy coredns -o yaml | yq 'del(.metadata.uid,.metadata.resourceVersion,.status)' >/work/.state/coredns-deploy.yaml
  [ -f /work/.state/Corefile ] || jp '{.data.Corefile}' -n kube-system cm coredns >/work/.state/Corefile
}
env_down() { local c; for c in ckne west cni; do kind delete cluster --name $c; done; docker rm -f gk-router gk-outside 2>/dev/null; }

use() { ln -sf "/work/$1.kubeconfig" ~/.kube/config; }
cilium_values() {
  cat <<Y
kubeProxyReplacement: true
k8sServiceHost: $1-control-plane
k8sServicePort: 6443
cluster: {name: $1, id: $2}
ipam: {operator: {clusterPoolIPv4PodCIDRList: ["$3"], clusterPoolIPv4MaskSize: 24}}
operator: {replicas: 1}
cni: {exclusive: false}
socketLB: {hostNamespaceOnly: true}
bpf: {masquerade: true}
gatewayAPI: {enabled: true}
bgpControlPlane: {enabled: true}
egressGateway: {enabled: true}
l2announcements: {enabled: true}
hubble: {relay: {enabled: true}, metrics: {enabled: ["dns", "drop:labelsContext=source_namespace,destination_namespace", "tcp", "flow"]}}
Y
}
# need_cilium: đưa cụm ckne về cấu hình chuẩn.
need_cilium() {
  use ckne
  kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1 || kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.7.1/standard-install.yaml
  local want; want=$(cilium_values ckne 1 10.10.0.0/16 | md5sum | cut -c1-8)
  if [ "$(jp '{.metadata.labels.gk-cilium}' ns kube-system 2>/dev/null)" != "$want" ]; then
    helm repo add cilium https://helm.cilium.io --force-update >/dev/null
    cilium_values ckne 1 10.10.0.0/16 | helm upgrade --install cilium cilium/cilium --version $CILIUM -n kube-system --reset-values -f -
    kubectl -n kube-system rollout restart ds/cilium deploy/cilium-operator
    kubectl -n kube-system rollout status ds/cilium --timeout=300s
    kubectl -n kube-system rollout status deploy/hubble-relay --timeout=300s
    kubectl label ns kube-system gk-cilium=$want --overwrite
  fi
}
cilium_changed() { kubectl label ns kube-system gk-cilium-; }  # bài này sẽ sửa Cilium, bài sau dựng lại

# reset_all: xóa đồ của bài trước, trả Cilium và CoreDNS về ban đầu.
reset_all() {
  need_cilium
  kubectl get ns -l gk-lab -o name | xargs -r kubectl delete --wait --timeout=120s
  local k; for k in ciliumloadbalancerippools ciliuml2announcementpolicies ciliumbgpclusterconfigs ciliumbgppeerconfigs ciliumbgpadvertisements ciliumegressgatewaypolicies ciliumclusterwidenetworkpolicies; do kubectl delete $k --all 2>/dev/null; done
  docker rm -f gk-router gk-outside >/dev/null 2>&1
  kubectl label node --all egress- node-role.lab/egress- >/dev/null
  kubectl -n kube-system create cm coredns --from-file=Corefile=/work/.state/Corefile --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n kube-system set image deploy/coredns coredns="$(yq '.spec.template.spec.containers[0].image' /work/.state/coredns-deploy.yaml)"
  kubectl -n kube-system scale deploy coredns --replicas=2; kubectl -n kube-system rollout restart deploy/coredns
  kubectl -n kube-system rollout status deploy/coredns --timeout=120s
}
new_ns() { fresh_ns "$@"; kubectl label ns "$@" gk-lab=1; }
lb_pool() {
  local p; p=$(lb_prefix)
  apply <<Y
apiVersion: cilium.io/v2
kind: CiliumLoadBalancerIPPool
metadata: {name: lab}
spec: {blocks: [{start: $p.100, stop: $p.150}]}
---
apiVersion: cilium.io/v2alpha1
kind: CiliumL2AnnouncementPolicy
metadata: {name: lab}
spec: {loadBalancerIPs: true, externalIPs: true, interfaces: ["^eth[0-9]+"]}
Y
}
# web <ns> <tên> [số pod] [text]
web() {
  apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $2, namespace: $1, labels: {app: $2}}
spec:
  replicas: ${3:-1}
  selector: {matchLabels: {app: $2}}
  template:
    metadata: {labels: {app: $2}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - {name: web, image: hashicorp/http-echo:1.0.0, args: ["-text=${4:-$2}", "-listen=:8080"], ports: [{containerPort: 8080}]}
---
apiVersion: v1
kind: Service
metadata: {name: $2, namespace: $1, labels: {app: $2}}
spec: {selector: {app: $2}, ports: [{name: http, port: 80, targetPort: 8080}]}
Y
}
# bin <ns> [tên]: httpbin
bin() {
  local n=${2:-httpbin}
  apply <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: $n, namespace: $1, labels: {app: $n}}
spec:
  selector: {matchLabels: {app: $n}}
  template:
    metadata: {labels: {app: $n}}
    spec:
      terminationGracePeriodSeconds: 1
      containers: [{name: httpbin, image: mccutchen/go-httpbin:2.26.0, ports: [{containerPort: 8080}]}]
---
apiVersion: v1
kind: Service
metadata: {name: $n, namespace: $1, labels: {app: $n}}
spec: {selector: {app: $n}, ports: [{name: http, port: 80, targetPort: 8080}]}
Y
}
# client <ns> [tên] [nhãn thêm]: pod có curl, dig, tcpdump
client() {
  local n=${2:-client}
  apply <<Y
apiVersion: v1
kind: ServiceAccount
metadata: {name: $n, namespace: $1}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: $n, namespace: $1, labels: {app: $n}}
spec:
  selector: {matchLabels: {app: $n}}
  template:
    metadata: {labels: {app: $n${3:+, $3}}}
    spec:
      serviceAccountName: $n
      terminationGracePeriodSeconds: 1
      containers: [{name: shell, image: $SHOOT, command: [sleep, infinity]}]
Y
}
sh_in() { kubectl -n "$1" exec "deploy/$2" -c shell -- "${@:3}"; }
from() { sh_in "$1" "$2" curl -s -m 5 "${@:3}"; }
fcode() { from "$1" "$2" -o /dev/null -w '%{http_code}' "${@:3}"; }
many() { local n=$1 i; shift; for ((i = 0; i < n; i++)); do "$@"; echo; done; }
outside() { docker rm -f gk-outside >/dev/null 2>&1; docker run -d --name gk-outside --network kind hashicorp/http-echo:1.0.0 -listen=:80 -text=outside >/dev/null; docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' gk-outside; }

need_istio() {
  kubectl get ns istio-system >/dev/null 2>&1 || istioctl install -y --set profile=minimal --set values.pilot.resources.requests.memory=128Mi --set values.pilot.resources.requests.cpu=50m --set values.global.proxy.resources.requests.cpu=10m "$@"
}
