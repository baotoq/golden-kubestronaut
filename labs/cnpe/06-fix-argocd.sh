DOMAIN=gitops MINUTES=9
TITLE="Sửa ứng dụng Argo CD không sync được"
DOC=https://argo-cd.readthedocs.io/en/stable/operator-manual/project-specification/
read -rd '' TASK <<'EOF'
The Argo CD Application billing (project finance) should run the folder deploy of http://gitea.gitea.svc:3000/lab/billing.git in the namespace billing. It does not work. There are three mistakes: in the Application, in the AppProject and in the Git repository (clone in /work/billing).

Repair all of them so that the Application is Synced and Healthy.
- The project finance may stay limited: only this repository, only the namespace billing. Do not use wildcards for them.
- Do not change the cluster by hand. The Application must stay on automatic sync.
EOF
read -rd '' HINT <<'EOF'
Đọc `status.conditions` và `status.operationState.message` của Application. Sửa từng lỗi một rồi xem lỗi tiếp theo.
EOF
read -rd '' WHY <<'EOF'
Lỗi 1: `path` sai thư mục. Lỗi 2: AppProject không cho phép namespace đích. Lỗi 3: manifest trong Git có selector không khớp nhãn pod.
AppProject là hàng rào: ứng dụng chỉ lấy từ repo được phép và chỉ triển khai tới nơi được phép.
EOF
setup() {
  only gitea argocd; new_ns billing; kubectl -n argocd delete appproject finance --ignore-not-found; rm -rf /work/billing; mkdir -p /work/billing/deploy
  cat >/work/billing/deploy/app.yaml <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: billing
spec:
  replicas: 1
  selector:
    matchLabels: {app: billing}
  template:
    metadata:
      labels: {app: biling}
    spec:
      containers:
      - name: billing
        image: hashicorp/http-echo:1.0.0
        args: ["-text=billing", "-listen=:8080"]
Y
  push_repo billing
  apply <<'Y'
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata: {name: finance, namespace: argocd}
spec:
  sourceRepos: [http://gitea.gitea.svc:3000/lab/billing.git]
  destinations: [{server: https://kubernetes.default.svc, namespace: finance}]
---
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: {name: billing, namespace: argocd}
spec:
  project: finance
  source: {repoURL: http://gitea.gitea.svc:3000/lab/billing.git, targetRevision: main, path: manifests}
  destination: {server: https://kubernetes.default.svc, namespace: billing}
  syncPolicy: {automated: {prune: true, selfHeal: true}}
Y
}
solve() {
kubectl -n argocd get application billing -o jsonpath='{.status.conditions}{"\n"}'
kubectl -n argocd patch application billing --type=merge -p '{"spec":{"source":{"path":"deploy"}}}'
kubectl -n argocd patch appproject finance --type=json -p '[{"op":"replace","path":"/spec/destinations/0/namespace","value":"billing"}]'
cd /work/billing
sed -i 's/app: biling/app: billing/' deploy/app.yaml
git commit -qam "Fix pod label"
git push -q
kubectl -n argocd annotate application billing argocd.argoproj.io/refresh=hard --overwrite
kubectl -n argocd wait application/billing --for=jsonpath='{.status.health.status}'=Healthy --timeout=3m
}
check() {
  WAIT=90 want "billing Synced và Healthy" is "Synced Healthy" jp '{.status.sync.status} {.status.health.status}' -n argocd application billing
  want "App đang chạy trong namespace billing" is 1 jp '{.status.readyReplicas}' -n billing deploy billing
  want "Project chỉ cho phép namespace billing" is billing jp '{.spec.destinations[*].namespace}' -n argocd appproject finance
  want "Project chỉ cho phép đúng repo" is http://gitea.gitea.svc:3000/lab/billing.git jp '{.spec.sourceRepos[*]}' -n argocd appproject finance
  want "Vẫn dùng project finance và tự sync" is "finance true" jp '{.spec.project} {.spec.syncPolicy.automated.selfHeal}' -n argocd application billing
}
