DOMAIN=traffic MINUTES=11
TITLE="Đưa Service ra mạng ngoài bằng BGP"
DOC=https://docs.cilium.io/en/stable/network/bgp-control-plane/bgp-control-plane-configuration/
read -rd '' TASK <<'EOF'
A router outside the cluster (container gk-router) speaks BGP with AS 65000. Its IP is in /work/router-ip. It accepts sessions from AS 65001.
The Service shop in the namespace store (type LoadBalancer, label expose=bgp) has no address yet.

1. Give LoadBalancer Services addresses from 198.51.100.0/24.
2. Let the two worker nodes (label role=edge) peer with the router, local AS 65001.
3. Advertise only the LoadBalancer addresses of Services with the label expose=bgp.

Test: docker exec gk-router vtysh -c 'show bgp summary' and docker exec gk-router wget -qO- http://<address>
EOF
read -rd '' HINT <<'EOF'
Bốn object: `CiliumLoadBalancerIPPool`, `CiliumBGPClusterConfig`, `CiliumBGPPeerConfig`, `CiliumBGPAdvertisement`.
PeerConfig tìm Advertisement bằng nhãn. Xem phiên: `cilium bgp peers`.
EOF
read -rd '' WHY <<'EOF'
IP pool cấp địa chỉ, còn BGP báo cho router biết địa chỉ đó nằm sau node nào. Thiếu một trong hai thì bên ngoài không vào được.
ClusterConfig chọn node và peer, PeerConfig giữ cấu hình phiên, Advertisement nói quảng bá cái gì. Nối với nhau bằng tên và nhãn.
EOF
setup() {
  reset_all; new_ns store; web store shop 2
  kubectl label node ckne-worker ckne-worker2 role=edge --overwrite
  kubectl -n store label svc shop expose=bgp; kubectl -n store patch svc shop -p '{"spec":{"type":"LoadBalancer"}}'
  local net; net=$(docker network inspect kind | jq -r '[.[0].IPAM.Config[].Subnet|select(test(":")|not)][0]')
  mkdir -p /tmp/frr; sed 's/^bgpd=no/bgpd=yes/' >/tmp/frr/daemons <<<$'bgpd=no\nzebra=yes\nvtysh_enable=yes\nzebra_options="  -A 127.0.0.1 -s 90000000"\nbgpd_options="   -A 127.0.0.1"'
  cat >/tmp/frr/frr.conf <<Y
router bgp 65000
 no bgp ebgp-requires-policy
 neighbor K8S peer-group
 neighbor K8S remote-as 65001
 bgp listen range $net peer-group K8S
Y
  touch /tmp/frr/vtysh.conf
  docker create --name gk-router --network kind --privileged quay.io/frrouting/frr:10.7.1
  docker cp /tmp/frr/. gk-router:/etc/frr/; docker start gk-router
  docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' gk-router >/work/router-ip
  ready store
}
solve() {
kubectl apply -f - <<EOF
apiVersion: cilium.io/v2
kind: CiliumLoadBalancerIPPool
metadata:
  name: public
spec:
  blocks:
  - cidr: 198.51.100.0/24
---
apiVersion: cilium.io/v2
kind: CiliumBGPClusterConfig
metadata:
  name: edge
spec:
  nodeSelector:
    matchLabels: {role: edge}
  bgpInstances:
  - name: main
    localASN: 65001
    peers:
    - name: router
      peerASN: 65000
      peerAddress: $(cat /work/router-ip)
      peerConfigRef: {name: router}
---
apiVersion: cilium.io/v2
kind: CiliumBGPPeerConfig
metadata:
  name: router
spec:
  families:
  - afi: ipv4
    safi: unicast
    advertisements:
      matchLabels: {advertise: public}
---
apiVersion: cilium.io/v2
kind: CiliumBGPAdvertisement
metadata:
  name: public
  labels: {advertise: public}
spec:
  advertisements:
  - advertisementType: Service
    service: {addresses: [LoadBalancerIP]}
    selector:
      matchLabels: {expose: bgp}
EOF
}
IP() { jp '{.status.loadBalancer.ingress[0].ip}' -n store svc shop; }
rt() { docker exec gk-router vtysh -c "$1"; }
check() {
  want "shop có địa chỉ 198.51.100.x" has '^198\.51\.100\.' IP
  WAIT=60 want "Router có 2 phiên BGP" is 2 sh -c "docker exec gk-router vtysh -c 'show bgp ipv4 unicast summary json' | jq '[.peers[]|select(.state==\"Established\")]|length'"
  want "Router học được route tới shop" has "$(IP)" rt 'show ip route bgp'
  want "Router gọi được shop" has '^shop' docker exec gk-router wget -T 5 -qO- "http://$(IP)"
  want "Chỉ quảng bá Service có expose=bgp" has 'bgp' jp '{.items[*].spec.advertisements[*].selector}' ciliumbgpadvertisement
}
