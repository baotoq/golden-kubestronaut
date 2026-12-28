DOMAIN=gitops MINUTES=9
TITLE="Argo CD: triển khai từ Git và tự sửa lệch"
DOC=https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/
read -rd '' TASK <<'EOF'
Argo CD runs in the namespace argocd. The Git repository http://gitea.gitea.svc:3000/lab/shop.git (branch main) has the manifests in the folder deploy. A clone is in /work/shop (git push works).

1. Create the Argo CD Application shop: source as above, destination namespace shop in this cluster. Argo CD creates the namespace.
2. It syncs by itself, removes what is removed in Git, and corrects manual changes.
3. Through Git only: change the web Deployment to 3 replicas, and remove the ConfigMap old. Wait until the cluster shows it.
EOF
read -rd '' HINT <<'EOF'
Ba công tắc trong `syncPolicy`: `automated.prune`, `automated.selfHeal`, và `syncOptions: [CreateNamespace=true]`.
Argo CD hỏi Git mỗi 30 giây ở lab này. Thúc ngay: `kubectl -n argocd annotate app shop argocd.argoproj.io/refresh=normal`.
EOF
read -rd '' WHY <<'EOF'
Chỉ bật `automated` thì Argo CD áp thay đổi mới từ Git, nhưng không xóa thứ đã bỏ (cần prune) và không sửa thay đổi tay trên cụm (cần selfHeal).
GitOps nghĩa là mọi thay đổi đi qua Git. Sửa bằng kubectl sẽ bị trả về như cũ.
EOF
setup() {
  only gitea argocd; kubectl delete ns shop --ignore-not-found; rm -rf /work/shop; mkdir -p /work/shop/deploy
  cat >/work/shop/deploy/web.yaml <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
spec:
  replicas: 1
  selector:
    matchLabels: {app: web}
  template:
    metadata:
      labels: {app: web}
    spec:
      containers:
      - name: web
        image: hashicorp/http-echo:1.0.0
        args: ["-text=web", "-listen=:8080"]
Y
  printf 'apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: old\ndata:\n  key: value\n' >/work/shop/deploy/old.yaml
  push_repo shop
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: shop
  namespace: argocd
spec:
  project: default
  source:
    repoURL: http://gitea.gitea.svc:3000/lab/shop.git
    targetRevision: main
    path: deploy
  destination:
    server: https://kubernetes.default.svc
    namespace: shop
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
    - CreateNamespace=true
EOF
kubectl -n argocd wait application/shop --for=jsonpath='{.status.health.status}'=Healthy --timeout=2m
cd /work/shop
sed -i 's/replicas: 1/replicas: 3/' deploy/web.yaml
git rm -q deploy/old.yaml
git commit -qam "Scale web, remove old config"
git push -q
kubectl -n argocd annotate application shop argocd.argoproj.io/refresh=normal --overwrite
kubectl -n argocd wait application/shop --for=jsonpath='{.status.sync.revision}'=$(git rev-parse HEAD) --timeout=2m
kubectl -n shop rollout status deployment web
}
heal() { kubectl -n shop scale deploy web --replicas=1 >/dev/null; sleep 8; is 3 jp '{.spec.replicas}' -n shop deploy web; }
check() {
  WAIT=60 want "Application Synced và Healthy" is "Synced Healthy" jp '{.status.sync.status} {.status.health.status}' -n argocd application shop
  want "Bật prune và selfHeal" is "true true" jp '{.spec.syncPolicy.automated.prune} {.spec.syncPolicy.automated.selfHeal}' -n argocd application shop
  want "web có 3 bản" is 3 jp '{.status.readyReplicas}' -n shop deploy web
  want "Số 3 đến từ Git" has 'replicas: 3' git -C /work/shop show origin/main:deploy/web.yaml
  want "ConfigMap old đã bị xóa" fails kubectl -n shop get cm old
  want "Sửa tay bị Argo CD trả lại" heal
}
