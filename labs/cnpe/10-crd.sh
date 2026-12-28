DOMAIN=platform MINUTES=10
TITLE="Tạo API riêng cho nền tảng bằng CRD"
DOC=https://kubernetes.io/docs/tasks/extend-kubernetes/custom-resources/custom-resource-definitions/
read -rd '' TASK <<'EOF'
Create the CustomResourceDefinition databases.platform.example.com (kind Database, short name db, namespaced, version v1).

1. spec.engine: required, only postgres or mysql. It cannot be changed after creation.
2. spec.replicas: integer, 1 to 5, default 1. For the engine postgres it must be an odd number.
3. spec.storage: string, required.
4. status is a subresource with status.phase (string).
5. kubectl get db shows the columns Engine, Replicas and Phase.
6. Create the Database orders in the namespace dev: postgres, 3 replicas, 10Gi. Set its status.phase to Ready.
7. All users with the built-in role edit must be able to manage Databases. Use the ClusterRole database-edit.
EOF
read -rd '' HINT <<'EOF'
Luật CEL đặt ở `x-kubernetes-validations`. Cấm sửa: `rule: self == oldSelf`. Luật nhìn nhiều trường thì đặt ở cấp `spec`.
Cộng thêm quyền vào role edit: nhãn `rbac.authorization.k8s.io/aggregate-to-edit: "true"`. Sửa status: `kubectl patch ... --subresource=status`.
EOF
read -rd '' WHY <<'EOF'
CRD là "hợp đồng" giữa đội nền tảng và người dùng. Kiểm tra ngay ở schema thì lỗi báo lúc apply, không đợi tới lúc controller chạy.
Tách status thành subresource để người dùng chỉ sửa spec, controller chỉ sửa status, hai bên không đè nhau.
EOF
setup() { only; kubectl delete crd databases.platform.example.com --ignore-not-found; kubectl delete clusterrole database-edit --ignore-not-found; new_ns dev; }
solve() {
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: databases.platform.example.com
spec:
  group: platform.example.com
  scope: Namespaced
  names: {kind: Database, plural: databases, singular: database, shortNames: [db]}
  versions:
  - name: v1
    served: true
    storage: true
    subresources:
      status: {}
    additionalPrinterColumns:
    - {name: Engine, type: string, jsonPath: .spec.engine}
    - {name: Replicas, type: integer, jsonPath: .spec.replicas}
    - {name: Phase, type: string, jsonPath: .status.phase}
    schema:
      openAPIV3Schema:
        type: object
        required: [spec]
        properties:
          spec:
            type: object
            required: [engine, storage]
            x-kubernetes-validations:
            - rule: self.engine != 'postgres' || self.replicas % 2 == 1
              message: postgres needs an odd number of replicas
            properties:
              engine:
                type: string
                enum: [postgres, mysql]
                x-kubernetes-validations:
                - rule: self == oldSelf
                  message: engine cannot be changed
              replicas: {type: integer, minimum: 1, maximum: 5, default: 1}
              storage: {type: string}
          status:
            type: object
            properties:
              phase: {type: string}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: database-edit
  labels:
    rbac.authorization.k8s.io/aggregate-to-edit: "true"
rules:
- apiGroups: [platform.example.com]
  resources: [databases]
  verbs: [get, list, watch, create, update, patch, delete]
EOF
kubectl wait --for=condition=Established crd/databases.platform.example.com
kubectl apply -f - <<'EOF'
apiVersion: platform.example.com/v1
kind: Database
metadata: {name: orders, namespace: dev}
spec: {engine: postgres, replicas: 3, storage: 10Gi}
EOF
kubectl -n dev patch database orders --subresource=status --type=merge -p '{"status":{"phase":"Ready"}}'
}
try() { printf 'apiVersion: platform.example.com/v1\nkind: Database\nmetadata: {name: t, namespace: dev}\nspec: {%s}\n' "$1" | kubectl create --dry-run=server -o json -f -; }
one() { [ "$(try 'engine: mysql, storage: 1Gi' | jq .spec.replicas)" = 1 ]; }
check() {
  WAIT=5 want "Database hợp lệ được nhận" try 'engine: postgres, replicas: 3, storage: 1Gi'
  WAIT=1 want "engine lạ bị từ chối" has 'Unsupported value' try 'engine: oracle, storage: 1Gi'
  WAIT=1 want "replicas mặc định là 1" one
  WAIT=1 want "replicas 6 bị từ chối" has 'less than or equal to 5' try 'engine: mysql, replicas: 6, storage: 1Gi'
  WAIT=1 want "postgres với số chẵn bị từ chối, mysql thì được" sh -c "$(declare -f try); ! try 'engine: postgres, replicas: 2, storage: 1Gi' && try 'engine: mysql, replicas: 2, storage: 1Gi'"
  WAIT=1 want "Thiếu storage bị từ chối" has 'spec.storage: Required' try 'engine: mysql'
  WAIT=1 want "Không đổi được engine" has 'Invalid value' kubectl -n dev patch database orders --type=merge -p '{"spec":{"engine":"mysql"}}' --dry-run=server
  WAIT=5 want "kubectl get db hiện đủ cột" has 'orders +postgres +3 +Ready' kubectl -n dev get db
  WAIT=5 want "status là subresource" is '{}' jp '{.spec.versions[0].subresources.status}' crd databases.platform.example.com
  WAIT=10 want "Role edit quản lý được Database" has databases kubectl get clusterrole edit -o yaml
}
