DOMAIN=platform MINUTES=13
TITLE="Crossplane: một YAML ngắn ra cả ứng dụng"
DOC=https://docs.crossplane.io/latest/get-started/get-started-with-composition/
read -rd '' TASK <<'EOF'
Crossplane v2 is installed, with the functions function-patch-and-transform and function-auto-ready.

1. Create the CompositeResourceDefinition webapps.platform.example.com (kind WebApp, namespaced, version v1): spec.image (string, required) and spec.replicas (integer, default 1).
2. Create the Composition webapp (mode Pipeline). For each WebApp it creates in the same namespace:
   - a Deployment with the image and replicas from the WebApp. The pods have the label app: <name of the WebApp>.
   - a Service, port 80 to 8080, that selects these pods.
3. The WebApp must become Ready when its resources are ready.
4. In the namespace team, create the WebApp hello with the image mccutchen/go-httpbin:2.26.0 and 2 replicas.
EOF
read -rd '' HINT <<'EOF'
XRD: `apiextensions.crossplane.io/v2`, `scope: Namespaced`. Composition vẫn là `apiextensions.crossplane.io/v1`.
Patch mặc định là `FromCompositeFieldPath`. Bước cuối của pipeline là `function-auto-ready`. Xem cây tài nguyên: `kubectl get webapp hello -n team -o yaml`.
EOF
read -rd '' WHY <<'EOF'
Người dùng chỉ thấy hai trường image và replicas. Phần khó (Deployment, Service, chính sách) nằm trong Composition do đội nền tảng giữ. Sửa Composition một lần là mọi WebApp đổi theo.
Từ Crossplane v2, tài nguyên tổng hợp nằm trong namespace và tạo được mọi loại tài nguyên Kubernetes. Kiểu Claim cũ không còn cần.
EOF
FN=xpkg.crossplane.io/crossplane-contrib
setup() {
  only crossplane-system; new_ns team
  kubectl delete composition webapp --ignore-not-found; kubectl delete xrd webapps.platform.example.com --ignore-not-found --timeout=60s
  apply <<Y
apiVersion: pkg.crossplane.io/v1
kind: Function
metadata: {name: function-patch-and-transform}
spec: {package: $FN/function-patch-and-transform:v0.11.4}
---
apiVersion: pkg.crossplane.io/v1
kind: Function
metadata: {name: function-auto-ready}
spec: {package: $FN/function-auto-ready:v0.7.6}
Y
  kubectl -n crossplane-system scale deploy --all --replicas=1
  kubectl wait function.pkg.crossplane.io --all --for=condition=Healthy --timeout=180s
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: apiextensions.crossplane.io/v2
kind: CompositeResourceDefinition
metadata: {name: webapps.platform.example.com}
spec:
  scope: Namespaced
  group: platform.example.com
  names: {kind: WebApp, plural: webapps}
  versions:
  - name: v1
    served: true
    referenceable: true
    schema:
      openAPIV3Schema:
        type: object
        properties:
          spec:
            type: object
            required: [image]
            properties:
              image: {type: string}
              replicas: {type: integer, default: 1}
---
apiVersion: apiextensions.crossplane.io/v1
kind: Composition
metadata: {name: webapp}
spec:
  compositeTypeRef: {apiVersion: platform.example.com/v1, kind: WebApp}
  mode: Pipeline
  pipeline:
  - step: resources
    functionRef: {name: function-patch-and-transform}
    input:
      apiVersion: pt.fn.crossplane.io/v1beta1
      kind: Resources
      resources:
      - name: deployment
        base:
          apiVersion: apps/v1
          kind: Deployment
          spec:
            selector: {matchLabels: {}}
            template:
              metadata: {labels: {}}
              spec:
                containers:
                - name: app
                  ports: [{containerPort: 8080}]
        patches:
        - {fromFieldPath: metadata.name, toFieldPath: 'spec.selector.matchLabels.app'}
        - {fromFieldPath: metadata.name, toFieldPath: 'spec.template.metadata.labels.app'}
        - {fromFieldPath: spec.image, toFieldPath: 'spec.template.spec.containers[0].image'}
        - {fromFieldPath: spec.replicas, toFieldPath: spec.replicas}
      - name: service
        base:
          apiVersion: v1
          kind: Service
          spec:
            ports: [{port: 80, targetPort: 8080}]
        patches:
        - {fromFieldPath: metadata.name, toFieldPath: spec.selector.app}
  - step: ready
    functionRef: {name: function-auto-ready}
EOF
kubectl wait xrd/webapps.platform.example.com --for=condition=Established --timeout=60s
kubectl apply -f - <<'EOF'
apiVersion: platform.example.com/v1
kind: WebApp
metadata: {name: hello, namespace: team}
spec:
  image: mccutchen/go-httpbin:2.26.0
  replicas: 2
EOF
kubectl -n team wait webapp/hello --for=condition=Ready --timeout=2m
}
second() { # một WebApp thứ hai, không khai replicas, phải ra đúng nhãn và 1 bản
  printf 'apiVersion: platform.example.com/v1\nkind: WebApp\nmetadata: {name: second, namespace: team}\nspec: {image: "mccutchen/go-httpbin:2.26.0"}\n' | apply
  is 1 jp '{.items[0].spec.replicas}' -n team deploy -l crossplane.io/composite=second && is second jp '{.items[0].spec.selector.app}' -n team svc -l crossplane.io/composite=second
}
check() {
  want "XRD nằm trong namespace và đã sẵn sàng" is "Namespaced True" jp '{.spec.scope} {.status.conditions[?(@.type=="Established")].status}' xrd webapps.platform.example.com
  want "Composition chạy kiểu Pipeline" is Pipeline jp '{.spec.mode}' composition webapp
  WAIT=60 want "WebApp hello Ready" is True jp '{.status.conditions[?(@.type=="Ready")].status}' -n team webapp hello
  want "Deployment có 2 bản đang chạy" is 2 jp '{.items[0].status.readyReplicas}' -n team deploy -l crossplane.io/composite=hello
  want "Service trỏ tới 2 pod đó" has '([0-9]+\.){3}[0-9]+ ([0-9]+\.){3}[0-9]+' jp '{.items[*].endpoints[*].addresses[0]}' -n team endpointslice -l kubernetes.io/service-name="$(jp '{.items[0].metadata.name}' -n team svc -l crossplane.io/composite=hello)"
  want "WebApp thứ hai cũng ra đúng" second
  kubectl -n team delete webapp second --ignore-not-found --wait=false >/dev/null 2>&1
}
