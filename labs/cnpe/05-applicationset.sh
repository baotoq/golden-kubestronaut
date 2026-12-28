DOMAIN=gitops MINUTES=10
TITLE="Nhiều môi trường: Kustomize và ApplicationSet"
DOC=https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/Generators-Git/
read -rd '' TASK <<'EOF'
The repository http://gitea.gitea.svc:3000/lab/orders.git (clone in /work/orders) has a Kustomize base in base and the overlay envs/dev.

1. Add the overlay envs/prod: 2 replicas, the image tag 1.0.0 of hashicorp/http-echo stays, the name prefix prod-, and the namespace orders-prod. Push it.
2. Create the ApplicationSet orders in argocd: one Application per folder in envs, named orders-<folder>, destination namespace orders-<folder>, automatic sync with prune, and the namespaces are created.
3. A new folder in envs must give a new environment without any change to the ApplicationSet.
EOF
read -rd '' HINT <<'EOF'
Git generator với `directories: [{path: envs/*}]`. Tên thư mục là `{{.path.basename}}` khi bật `goTemplate: true`.
Kustomize: `replicas`, `namePrefix`, `namespace`, `resources: [../../base]`.
EOF
read -rd '' WHY <<'EOF'
Base giữ phần chung, overlay chỉ giữ phần khác nhau. Thêm môi trường là thêm thư mục, không phải chép lại cả bộ YAML.
ApplicationSet xóa Application khi thư mục biến mất, và kéo theo xóa tài nguyên. Với prod nên cân nhắc `preserveResourcesOnDeletion`.
EOF
setup() {
  only gitea argocd; kubectl delete ns orders-dev orders-prod orders-test --ignore-not-found; rm -rf /work/orders; mkdir -p /work/orders/base /work/orders/envs/dev; cd /work/orders
  printf 'resources: [app.yaml]\n' >base/kustomization.yaml
  cat >base/app.yaml <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: orders
spec:
  replicas: 1
  selector:
    matchLabels: {app: orders}
  template:
    metadata:
      labels: {app: orders}
    spec:
      containers:
      - name: orders
        image: hashicorp/http-echo:1.0.0
        args: ["-text=orders", "-listen=:8080"]
Y
  printf 'resources: [../../base]\nnamespace: orders-dev\nnamePrefix: dev-\n' >envs/dev/kustomization.yaml; push_repo orders
}
solve() {
cd /work/orders
mkdir -p envs/prod
cat > envs/prod/kustomization.yaml <<'EOF'
resources:
- ../../base
namespace: orders-prod
namePrefix: prod-
replicas:
- name: orders
  count: 2
EOF
kubectl kustomize envs/prod
git add envs/prod
git commit -qm "Add prod"
git push -q
kubectl apply -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: orders
  namespace: argocd
spec:
  goTemplate: true
  goTemplateOptions: ["missingkey=error"]
  generators:
  - git:
      repoURL: http://gitea.gitea.svc:3000/lab/orders.git
      revision: main
      directories:
      - path: envs/*
      requeueAfterSeconds: 20
  template:
    metadata:
      name: 'orders-{{.path.basename}}'
    spec:
      project: default
      source:
        repoURL: http://gitea.gitea.svc:3000/lab/orders.git
        targetRevision: main
        path: '{{.path.path}}'
      destination:
        server: https://kubernetes.default.svc
        namespace: 'orders-{{.path.basename}}'
      syncPolicy:
        automated: {prune: true}
        syncOptions: [CreateNamespace=true]
EOF
}
check() {
  want "ApplicationSet dùng Git generator theo thư mục" has 'envs/\*' jp '{.spec.generators[*].git.directories[*].path}' -n argocd applicationset orders
  WAIT=90 want "Có orders-dev và orders-prod, đều Synced" is "Synced Synced" sh -c 'for a in orders-dev orders-prod; do kubectl -n argocd get application $a -o jsonpath="{.status.sync.status} "; done | xargs'
  WAIT=60 want "prod có 2 bản, tên có tiền tố prod-" is 2 jp '{.status.readyReplicas}' -n orders-prod deploy prod-orders
  want "dev vẫn 1 bản" is 1 jp '{.status.readyReplicas}' -n orders-dev deploy dev-orders
  want "Overlay prod nằm trong Git" git -C /work/orders cat-file -e origin/main:envs/prod/kustomization.yaml
  want "Bật prune" is true jp '{.spec.template.spec.syncPolicy.automated.prune}' -n argocd applicationset orders
}
