# Máy làm lab: Linux có sẵn công cụ, mỗi cert một target (docker build --target ica).
ARG BASE=debian:trixie-slim
FROM ${BASE} AS common
ARG TARGETARCH
ARG KUBECTL=v1.37.4 KIND=v0.33.0 HELM=v3.22.2 YQ=v4.55.1
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash bash-completion ca-certificates curl wget git jq vim-tiny nano less man-db openssl openssh-client \
    iproute2 iputils-ping bind9-dnsutils tcpdump netcat-openbsd procps docker-cli \
 && rm -rf /var/lib/apt/lists/* && ln -sf /usr/bin/vim.tiny /usr/local/bin/vim
RUN set -e; cd /usr/local/bin; \
    curl -fsSLo kubectl https://dl.k8s.io/release/$KUBECTL/bin/linux/$TARGETARCH/kubectl; \
    curl -fsSLo kind https://github.com/kubernetes-sigs/kind/releases/download/$KIND/kind-linux-$TARGETARCH; \
    curl -fsSLo yq https://github.com/mikefarah/yq/releases/download/$YQ/yq_linux_$TARGETARCH; \
    curl -fsSL https://get.helm.sh/helm-$HELM-linux-$TARGETARCH.tar.gz | tar xz --strip-components=1 linux-$TARGETARCH/helm; \
    chmod +x kubectl kind yq helm
COPY bashrc /root/.bashrc
RUN ln -s /labs/cli.sh /usr/local/bin/lab
WORKDIR /work
CMD ["sleep", "infinity"]

# LFCS cần máy ảo thật (LVM, SELinux, khởi động lại), nên chạy QEMU ngay trong container.
FROM common AS lfcs
ARG TARGETARCH
RUN apt-get update && apt-get install -y --no-install-recommends qemu-utils xorriso slapd ldap-utils e2fsprogs \
    $([ $TARGETARCH = arm64 ] && echo qemu-system-arm qemu-efi-aarch64 || echo qemu-system-x86) \
 && rm -rf /var/lib/apt/lists/*

FROM common AS ica
ARG ISTIO=1.31.6 ISTIO_OLD=1.30.10
RUN set -e; cd /usr/local/bin; \
    curl -fsSL https://github.com/istio/istio/releases/download/$ISTIO_OLD/istioctl-$ISTIO_OLD-linux-$TARGETARCH.tar.gz | tar xz; \
    mv istioctl istioctl-old; \
    curl -fsSL https://github.com/istio/istio/releases/download/$ISTIO/istioctl-$ISTIO-linux-$TARGETARCH.tar.gz | tar xz; \
    istioctl completion bash > /etc/bash_completion.d/istioctl

FROM ica AS ckne
ARG CILIUM_CLI=v0.20.3 HUBBLE=v1.20.6
RUN set -e; cd /usr/local/bin; \
    curl -fsSL https://github.com/cilium/cilium-cli/releases/download/$CILIUM_CLI/cilium-linux-$TARGETARCH.tar.gz | tar xz; \
    curl -fsSL https://github.com/cilium/hubble/releases/download/$HUBBLE/hubble-linux-$TARGETARCH.tar.gz | tar xz

FROM common AS cnpe
ARG ARGOCD=v3.6.7 ROLLOUTS=v1.11.0 KYVERNO=v1.20.0 TKN=0.47.1 TRIVY=0.77.0
RUN set -e; cd /usr/local/bin; \
    X=$([ $TARGETARCH = arm64 ] && echo arm64 || echo x86_64); T=$([ $TARGETARCH = arm64 ] && echo ARM64 || echo 64bit); \
    K=$([ $TARGETARCH = arm64 ] && echo aarch64 || echo x86_64); \
    curl -fsSLo argocd https://github.com/argoproj/argo-cd/releases/download/$ARGOCD/argocd-linux-$TARGETARCH; \
    curl -fsSLo kubectl-argo-rollouts https://github.com/argoproj/argo-rollouts/releases/download/$ROLLOUTS/kubectl-argo-rollouts-linux-$TARGETARCH; \
    curl -fsSL https://github.com/kyverno/kyverno/releases/download/$KYVERNO/kyverno-cli_${KYVERNO}_linux_$X.tar.gz | tar xz kyverno; \
    curl -fsSL https://github.com/tektoncd/cli/releases/download/v$TKN/tkn_${TKN}_Linux_$K.tar.gz | tar xz tkn; \
    curl -fsSL https://github.com/aquasecurity/trivy/releases/download/v$TRIVY/trivy_${TRIVY}_Linux-$T.tar.gz | tar xz trivy; \
    chmod +x argocd kubectl-argo-rollouts
