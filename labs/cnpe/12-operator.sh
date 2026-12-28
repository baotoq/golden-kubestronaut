DOMAIN=platform MINUTES=9
TITLE="Vận hành cơ sở dữ liệu bằng Operator"
DOC=https://cloudnative-pg.io/documentation/current/
read -rd '' TASK <<'EOF'
The CloudNativePG operator is installed. In the namespace db:

1. Create the PostgreSQL Cluster orders: 2 instances, 1Gi storage, a database orders owned by the user orders, and the parameter max_connections 150.
2. Create the table paid with one row in the database orders. (The psql command is in the database pods.)
3. Simulate a failure: delete the pod of the primary together with its volume claim. The operator must repair the cluster and the row must still be there.
4. Write the name of the new primary pod into /work/primary.txt
EOF
read -rd '' HINT <<'EOF'
`kubectl explain cluster.spec.bootstrap.initdb`. Primary hiện tại: `.status.currentPrimary`. Trong pod: `psql orders -c "..."`.
EOF
read -rd '' WHY <<'EOF'
Operator là vòng lặp điều khiển có kiến thức vận hành: nó tự bầu primary mới, tự tạo lại bản sao, tự đổi Service ghi sang pod mới.
StatefulSet thường không làm được vậy, vì nó chỉ biết tạo lại pod, không biết pod nào là primary.
EOF
setup() { only cnpg-system; new_ns db; rm -f /work/primary.txt; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: {name: orders, namespace: db}
spec:
  instances: 2
  storage: {size: 1Gi}
  bootstrap:
    initdb: {database: orders, owner: orders}
  postgresql:
    parameters:
      max_connections: "150"
EOF
kubectl -n db wait cluster/orders --for=condition=Ready --timeout=5m
P=$(kubectl -n db get cluster orders -o jsonpath='{.status.currentPrimary}')
kubectl -n db exec $P -c postgres -- psql orders -c "create table paid (id int); insert into paid values (1);"
sleep 5
kubectl -n db delete pvc/$P pod/$P --wait=false
until N=$(kubectl -n db get cluster orders -o jsonpath='{.status.currentPrimary}') && [ "$N" != "$P" ]; do sleep 2; done
kubectl -n db wait pod/$N --for=condition=Ready --timeout=2m
echo $N > /work/primary.txt
kubectl -n db exec $N -c postgres -- psql orders -c "select * from paid"
}
prim() { jp '{.status.currentPrimary}' -n db cluster orders; }
q() { kubectl -n db exec "$(prim)" -c postgres -- psql -At "${@:2}" -c "$1"; }
check() {
  WAIT=180 want "Cụm khỏe, đủ 2 bản" is 2 jp '{.status.readyInstances}' -n db cluster orders
  want "max_connections là 150" is 150 q 'show max_connections'
  want "Database orders thuộc user orders" is orders q "select pg_get_userbyid(datdba) from pg_database where datname='orders'"
  want "Dữ liệu còn sau sự cố" is 1 q 'select count(*) from paid' orders
  want "Primary đã đổi so với lúc đầu" fails is orders-1 prim
  want "Ghi đúng tên primary mới" sh -c "[ \"\$(cat /work/primary.txt)\" = \"$(prim)\" ]"
}
