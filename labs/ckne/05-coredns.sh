DOMAIN=service MINUTES=9
TITLE="Tùy chỉnh CoreDNS"
DOC=https://kubernetes.io/docs/tasks/administer-cluster/dns-custom-nameservers/
read -rd '' TASK <<'EOF'
Change CoreDNS (ConfigMap coredns in kube-system) so that every pod can resolve these names. Existing names must still work.

1. api.old.example.com resolves to the address of the Service api in the namespace store, without a fixed IP.
2. printer.office.example resolves to 192.0.2.50. No other DNS server knows this name.
3. All names under corp.example are forwarded to the DNS server at the Service corp-dns in the namespace corp (port 53).
4. CoreDNS logs every query.
EOF
read -rd '' HINT <<'EOF'
Plugin cần dùng: `rewrite name`, `hosts` (nhớ `fallthrough`), `log`, và một server block riêng `corp.example:53`.
`forward` cần IP. Lấy ClusterIP của corp-dns.
EOF
read -rd '' WHY <<'EOF'
`hosts` mà thiếu `fallthrough` sẽ trả NXDOMAIN cho mọi tên khác. Đây là lỗi làm hỏng DNS cả cụm hay gặp nhất.
Miền riêng đặt ở server block riêng thì không đụng tới DNS của cụm. Plugin `reload` tự nạp lại sau khoảng 30 giây, hoặc restart deployment cho nhanh.
EOF
setup() {
  reset_all; new_ns store corp; web store api; client store
  apply <<'Y'
apiVersion: v1
kind: ConfigMap
metadata: {name: dns, namespace: corp}
data:
  Corefile: |
    corp.example:53 {
      hosts {
        10.99.0.7 wiki.corp.example
      }
    }
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: corp-dns, namespace: corp}
spec:
  selector: {matchLabels: {app: corp-dns}}
  template:
    metadata: {labels: {app: corp-dns}}
    spec:
      containers: [{name: dns, image: coredns/coredns:1.14.0, args: [-conf, /etc/coredns/Corefile], volumeMounts: [{name: c, mountPath: /etc/coredns}]}]
      volumes: [{name: c, configMap: {name: dns}}]
---
apiVersion: v1
kind: Service
metadata: {name: corp-dns, namespace: corp}
spec: {selector: {app: corp-dns}, ports: [{name: udp, port: 53, protocol: UDP}, {name: tcp, port: 53}]}
Y
  ready store; ready corp
}
solve() {
CORP=$(kubectl -n corp get service corp-dns -o jsonpath='{.spec.clusterIP}')
kubectl -n kube-system get configmap coredns -o jsonpath='{.data.Corefile}' > /tmp/Corefile
# thêm 3 plugin vào đầu block .:53, và một block mới ở cuối
sed -i '/^\.:53 {/a\    log\n    rewrite name api.old.example.com api.store.svc.cluster.local\n    hosts {\n        192.0.2.50 printer.office.example\n        fallthrough\n    }' /tmp/Corefile
cat >> /tmp/Corefile <<EOF
corp.example:53 {
    log
    forward . $CORP
}
EOF
kubectl -n kube-system create configmap coredns --from-file=Corefile=/tmp/Corefile --dry-run=client -o yaml | kubectl apply -f -
kubectl -n kube-system rollout restart deployment coredns
kubectl -n kube-system rollout status deployment coredns
}
d() { sh_in store client dig +short +time=2 +tries=1 "$1"; }
logs() { local t="t$RANDOM.store.svc.cluster.local"; d "$t"; sleep 1; kubectl -n kube-system logs -l k8s-app=kube-dns --tail=200 | grep -q "$t"; }
check() {
  want "api.old.example.com ra IP của api" has "$(jp '{.spec.clusterIP}' -n store svc api)" d api.old.example.com
  want "Không ghi cứng IP của api" hasnt "$(jp '{.spec.clusterIP}' -n store svc api)" jp '{.data.Corefile}' -n kube-system cm coredns
  want "printer.office.example ra 192.0.2.50" is 192.0.2.50 d printer.office.example
  want "wiki.corp.example hỏi đúng DNS của corp" is 10.99.0.7 d wiki.corp.example
  want "Tên trong cụm vẫn chạy" has '^10\.96\.' d kubernetes.default.svc.cluster.local
  want "CoreDNS ghi log truy vấn" logs
}
