# Phòng lab CNPE: kind 2 node. Công cụ (Argo CD, Kyverno, Prometheus…) chỉ được cài khi bài cần tới.
ARGOCD_CHART=10.20.14 ROLLOUTS_CHART=2.44.2 KYVERNO_CHART=3.10.0 KPS_CHART=96.11.1 CNPG_CHART=0.30.0
TOOLS="gitea argocd argo-rollouts tekton-pipelines crossplane-system kyverno monitoring cnpg-system"

env_up() {
  kind_up cnpe "$root/env/kind.yaml"
  kubectl taint node cnpe-control-plane node-role.kubernetes.io/control-plane- 2>/dev/null
  metallb_up
  helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ >/dev/null
  helm_up metrics-server metrics-server/metrics-server -n kube-system --version 3.14.0 --set 'args={--kubelet-insecure-tls}'
}
env_down() { kind delete cluster --name cnpe; }

# only <công cụ...>: bật đúng các công cụ này, tắt bớt phần còn lại cho nhẹ máy, xóa đồ của bài trước
only() {
  kubectl get application,applicationset -A -o name 2>/dev/null | xargs -r -I{} kubectl -n argocd patch {} --type=merge -p '{"metadata":{"finalizers":null}}'
  kubectl -n argocd delete application,applicationset --all 2>/dev/null
  kubectl get ns -l gk-lab -o name | xargs -r kubectl delete --wait --timeout=150s
  local t; for t in $TOOLS; do
    case " $* " in *" $t "*) install_$(tr - _ <<<"$t"); [ "$t" = kyverno ] || wake "$t" ;;
    *) if [ "$t" = kyverno ]; then helm -n kyverno status kyverno >/dev/null 2>&1 && helm -n kyverno uninstall kyverno --wait
       elif kubectl get ns "$t" >/dev/null 2>&1; then kubectl -n "$t" scale deploy --all --replicas=0; kubectl -n "$t" scale sts --all --replicas=0; fi ;; esac
  done 2>/dev/null
}
wake() { kubectl -n "$1" scale deploy --all --replicas=1; kubectl -n "$1" scale sts --all --replicas=1; kubectl -n "$1" rollout status deploy --timeout=240s; kubectl -n "$1" rollout status sts --timeout=240s; }
have() { kubectl -n "$1" get deploy -o name 2>/dev/null | grep -q .; }
new_ns() { fresh_ns "$@"; kubectl label ns "$@" gk-lab=1; }

install_gitea() {
  have gitea && return
  kubectl create ns gitea
  apply <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata: {name: gitea, namespace: gitea}
spec:
  strategy: {type: Recreate}
  selector: {matchLabels: {app: gitea}}
  template:
    metadata: {labels: {app: gitea}}
    spec:
      securityContext: {fsGroup: 1000}
      containers:
      - name: gitea
        image: docker.gitea.com/gitea:1.25-rootless
        env:
        - {name: GITEA__security__INSTALL_LOCK, value: "true"}
        - {name: GITEA__database__DB_TYPE, value: sqlite3}
        - {name: GITEA__database__PATH, value: /var/lib/gitea/gitea.db}
        - {name: GITEA__repository__ENABLE_PUSH_CREATE_USER, value: "true"}
        - {name: GITEA__repository__DEFAULT_PUSH_CREATE_PRIVATE, value: "false"}
        - {name: GITEA__server__ROOT_URL, value: "http://gitea.gitea.svc:3000/"}
        ports: [{containerPort: 3000}]
        readinessProbe: {httpGet: {path: /api/healthz, port: 3000}, periodSeconds: 3}
        volumeMounts: [{name: d, mountPath: /var/lib/gitea}]
      volumes: [{name: d, persistentVolumeClaim: {claimName: gitea}}]
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata: {name: gitea, namespace: gitea}
spec: {accessModes: [ReadWriteOnce], resources: {requests: {storage: 1Gi}}}
---
apiVersion: v1
kind: Service
metadata: {name: gitea, namespace: gitea}
spec: {type: LoadBalancer, selector: {app: gitea}, ports: [{port: 3000}]}
Y
  kubectl -n gitea rollout status deploy/gitea --timeout=240s
  kubectl -n gitea exec deploy/gitea -- gitea admin user create --admin --username lab --password lab12345 --email lab@example.com --must-change-password=false
}
GIT() { echo "http://lab:lab12345@$(jp '{.status.loadBalancer.ingress[0].ip}' -n gitea svc gitea):3000/lab"; }
# push_repo <tên>: đẩy thư mục /work/<tên> thành repo mới (nhánh main), xóa repo cũ
push_repo() {
  local u; u=$(GIT); curl -s -X DELETE "${u/\/lab//api/v1/repos/lab}/$1" >/dev/null
  git config --global user.name lab; git config --global user.email lab@example.com; git config --global init.defaultBranch main; git config --global advice.detachedHead false
  ( cd "/work/$1" && rm -rf .git && git init -q && git add . && git commit -qm "Initial" && git remote add origin "$u/$1.git" && git push -q -u origin main )
}

install_argocd() {
  have argocd || { helm repo add argo https://argoproj.github.io/argo-helm --force-update; helm_up argocd argo/argo-cd -n argocd --version "$ARGOCD_CHART" --set dex.enabled=false --set notifications.enabled=false --set 'configs.params.server\.insecure=true' --set-string 'configs.cm.timeout\.reconciliation=30s'; }
}
install_argo_rollouts() {
  have argo-rollouts || { helm repo add argo https://argoproj.github.io/argo-helm --force-update; helm_up argo-rollouts argo/argo-rollouts -n argo-rollouts --version "$ROLLOUTS_CHART" --set controller.replicas=1; }
}
install_tekton_pipelines() {
  have tekton-pipelines || { kubectl apply -f https://github.com/tektoncd/pipeline/releases/download/v1.20.0/release.yaml; kubectl -n tekton-pipelines rollout status deploy --timeout=240s; }
}
install_crossplane_system() {
  have crossplane-system || { helm repo add crossplane-stable https://charts.crossplane.io/stable --force-update; helm_up crossplane crossplane-stable/crossplane -n crossplane-system --version 2.5.0; }
}
install_kyverno() { helm repo add kyverno https://kyverno.github.io/kyverno/ --force-update; helm_up kyverno kyverno/kyverno -n kyverno --version "$KYVERNO_CHART"; }
install_monitoring() {
  have monitoring || { helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
    helm_up kps prometheus-community/kube-prometheus-stack -n monitoring --version "$KPS_CHART" --set grafana.enabled=false --set nodeExporter.enabled=false --set kubeControllerManager.enabled=false --set kubeScheduler.enabled=false --set kubeEtcd.enabled=false --set kubeProxy.enabled=false --set prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues=true --set prometheus.prometheusSpec.scrapeInterval=5s --set prometheus.prometheusSpec.evaluationInterval=5s --set prometheus.service.type=LoadBalancer; }
}
install_cnpg_system() { have cnpg-system || { helm repo add cnpg https://cloudnative-pg.github.io/charts --force-update; helm_up cnpg cnpg/cloudnative-pg -n cnpg-system --version "$CNPG_CHART"; }; }
