# Hàm dùng chung cho mọi lab.
PASSED=0 FAILED=0
NODE_IMAGE=${NODE_IMAGE:-kindest/node:v1.37.0}
bold() { printf '\e[1m%s\e[0m\n' "$*"; }
dim() { printf '\e[2m%s\e[0m\n' "$*"; }
good() { printf '\e[32m%s\e[0m\n' "$*"; }
bad() { printf '\e[31m%s\e[0m\n' "$*"; }
die() { bad "$*" >&2; exit 1; }

# want <mô tả> <lệnh...>: đậu khi lệnh thành công. Thử lại tối đa WAIT giây (mặc định 20).
want() {
  local what=$1 end=$((SECONDS + ${WAIT:-20})); shift
  while ! "$@" >/dev/null 2>&1; do
    if ((SECONDS >= end)); then FAILED=$((FAILED + 1)); bad "✗ $what"; return; fi
    sleep 1
  done
  PASSED=$((PASSED + 1)); good "✓ $what"
}
# has <chuỗi> <lệnh...>: kết quả có chứa chuỗi (regex).
has() { local re=$1; shift; "$@" 2>&1 | grep -Eq -- "$re"; }
# hasnt <chuỗi> <lệnh...>: lệnh chạy được và kết quả không chứa chuỗi.
hasnt() { local re=$1 out; shift; out=$("$@" 2>&1) && ! grep -Eq -- "$re" <<<"$out"; }
# is <giá trị> <lệnh...>: kết quả đúng bằng giá trị.
is() { local v=$1; shift; [ "$("$@" 2>/dev/null)" = "$v" ]; }
fails() { ! "$@"; }

# Lời giải là thân hàm solve() trong file bài lab.
# Dấu } nằm trong heredoc không phải là hết hàm.
solution_of() {
  awk '!on { on = /^solve\(\) \{$/; next }
       tag == "" && /^}$/ { exit }
       { print }
       tag != "" { if ($0 == tag) tag = ""; next }
       match($0, /<<.?[A-Z]+/) { tag = substr($0, RSTART + 2, RLENGTH - 2); gsub(/[^A-Z]/, "", tag) }' "$1"
}

apply() { kubectl apply -f - ; }
# fresh_ns <ns...>: xóa sạch rồi tạo lại namespace.
fresh_ns() {
  kubectl delete ns "$@" --ignore-not-found --wait --timeout=120s
  local n; for n; do kubectl create ns "$n"; done
}
jp() { kubectl get "${@:2}" -o jsonpath="$1"; }
ready() { kubectl -n "$1" rollout status deploy --timeout=180s; }
# code <curl args...>: in mã HTTP
code() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$@"; }

# kind_up <tên cụm> <file config>
kind_up() {
  # nhiều cụm trên một máy cần nhiều inotify hơn mức mặc định, nếu không node sẽ kẹt lúc khởi động
  docker run --rm --privileged --entrypoint sysctl "$NODE_IMAGE" -qw fs.inotify.max_user_instances=1024 fs.inotify.max_user_watches=524288 >/dev/null 2>&1 || true
  if ! kind get clusters 2>/dev/null | grep -qx "$1"; then
    kind create cluster --name "$1" --config "$2" --image "$NODE_IMAGE" --kubeconfig /tmp/kc-host "${@:3}" || die "Không tạo được cụm $1"
  fi
  mkdir -p ~/.kube; kind get kubeconfig --name "$1" --internal >"/work/$1.kubeconfig"
  ln -sf "/work/$1.kubeconfig" ~/.kube/config
}
helm_up() { helm upgrade --install "$@" --create-namespace --wait --timeout 6m; }
# metallb_up: cấp IP thật cho Service LoadBalancer, trong mạng docker "kind".
metallb_up() {
  kubectl get ns metallb-system >/dev/null 2>&1 && return
  kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.16.2/config/manifests/metallb-native.yaml
  kubectl -n metallb-system rollout status deploy/controller --timeout=180s
  kubectl -n metallb-system rollout status ds/speaker --timeout=180s
  local p; p=$(lb_prefix)
  until apply <<Y
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata: {name: pool, namespace: metallb-system}
spec: {addresses: ["$p.200-$p.250"]}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata: {name: l2, namespace: metallb-system}
Y
  do sleep 2; done
}
# 3 số đầu của dải IP dành cho LoadBalancer, ví dụ 172.18.255
lb_prefix() { docker network inspect kind | jq -r '[.[0].IPAM.Config[].Subnet|select(test(":")|not)][0]' | awk -F. '{print $1"."$2"."(($0 ~ /\/16$/)?"255":$3)}'; }
