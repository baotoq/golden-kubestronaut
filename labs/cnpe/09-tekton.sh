DOMAIN=gitops MINUTES=12
TITLE="Tekton: kiểm tra rồi cập nhật Git"
DOC=https://tekton.dev/docs/pipelines/pipelines/
read -rd '' TASK <<'EOF'
Tekton Pipelines is installed. The Git repository http://gitea.gitea.svc:3000/lab/shipit.git has the file deploy/kustomization.yaml with an image tag (newTag). In the namespace ci the Secret git has the keys username and password.

Create in the namespace ci:
1. Task check: parameter tag. It fails when tag is not like 1.2.3 (three numbers).
2. Task bump: parameters repo and tag. It clones the repository, writes the new tag into deploy/kustomization.yaml, commits and pushes to main. Take the login from the Secret, do not write it into the Task. The image alpine/git:2.49.1 has git and sed.
3. Pipeline release: parameters repo and tag. It runs check first and bump after it.
4. Run the Pipeline with the tag 1.1.0. The new tag must be in Git.
5. Run it with the tag latest. This run must fail and Git must not change.
EOF
read -rd '' HINT <<'EOF'
Thứ tự: `runAfter: [check]`. Chạy nhanh: `tkn pipeline start release -n ci -p tag=1.1.0 -p repo=... --showlog`.
Đưa tham số vào script qua `env`, không chèn thẳng `$(params.tag)` vào giữa lệnh shell.
EOF
read -rd '' WHY <<'EOF'
Trong GitOps, pipeline CI không gọi kubectl vào cụm. Nó chỉ sửa Git, rồi Argo CD hoặc Flux lo phần triển khai. Nhờ vậy CI không cần quyền trên cụm.
Chèn thẳng tham số vào script là lỗ hổng chèn lệnh: người chạy có thể truyền `1.0; rm -rf /`. Đi qua biến môi trường thì an toàn.
EOF
setup() {
  only gitea tekton-pipelines; new_ns ci
  kubectl -n ci create secret generic git --from-literal=username=lab --from-literal=password=lab12345
  rm -rf /work/shipit; mkdir -p /work/shipit/deploy
  printf 'resources: []\nimages:\n- name: hashicorp/http-echo\n  newTag: 1.0.0\n' >/work/shipit/deploy/kustomization.yaml; push_repo shipit
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: tekton.dev/v1
kind: Task
metadata: {name: check, namespace: ci}
spec:
  params: [{name: tag}]
  steps:
  - name: check
    image: alpine/git:2.49.1
    env: [{name: TAG, value: $(params.tag)}]
    script: |
      #!/bin/sh
      echo "$TAG" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
---
apiVersion: tekton.dev/v1
kind: Task
metadata: {name: bump, namespace: ci}
spec:
  params: [{name: repo}, {name: tag}]
  steps:
  - name: bump
    image: alpine/git:2.49.1
    env:
    - {name: TAG, value: $(params.tag)}
    - {name: REPO, value: $(params.repo)}
    - {name: GIT_USER, valueFrom: {secretKeyRef: {name: git, key: username}}}
    - {name: GIT_PASS, valueFrom: {secretKeyRef: {name: git, key: password}}}
    script: |
      #!/bin/sh
      set -e
      git config --global credential.helper '!f() { echo "username=$GIT_USER"; echo "password=$GIT_PASS"; }; f'
      git config --global user.name ci
      git config --global user.email ci@example.com
      git clone "$REPO" /tmp/repo
      cd /tmp/repo
      sed -i "s/newTag: .*/newTag: $TAG/" deploy/kustomization.yaml
      git commit -am "Release $TAG"
      git push origin main
---
apiVersion: tekton.dev/v1
kind: Pipeline
metadata: {name: release, namespace: ci}
spec:
  params: [{name: repo}, {name: tag}]
  tasks:
  - name: check
    taskRef: {name: check}
    params: [{name: tag, value: $(params.tag)}]
  - name: bump
    runAfter: [check]
    taskRef: {name: bump}
    params:
    - {name: repo, value: $(params.repo)}
    - {name: tag, value: $(params.tag)}
EOF
R=http://gitea.gitea.svc:3000/lab/shipit.git
tkn pipeline start release -n ci -p repo=$R -p tag=1.1.0 --showlog
tkn pipeline start release -n ci -p repo=$R -p tag=latest --showlog || true
}
runs() { kubectl -n ci get pipelinerun -o json | jq -r '.items[] | "\(.spec.params[]|select(.name=="tag").value)=\(.status.conditions[0].status)"'; }
check() {
  want "Pipeline chạy check rồi mới tới bump" has check jp '{.spec.tasks[?(@.taskRef.name=="bump")].runAfter}' -n ci pipeline release
  WAIT=60 want "Lần chạy với 1.1.0 thành công" has '^1\.1\.0=True' runs
  WAIT=60 want "Lần chạy với latest bị chặn" has '^latest=False' runs
  want "Git có tag 1.1.0" sh -c 'cd /work/shipit && git fetch -q && git show origin/main:deploy/kustomization.yaml | grep -q "newTag: 1.1.0"'
  want "Task lấy đăng nhập từ Secret" has 'secretKeyRef|"secret"|secretName' kubectl -n ci get task bump -o json
  want "Không ghi mật khẩu vào Task" hasnt lab12345 kubectl -n ci get task bump -o yaml
}
