# Nội dung ôn từng cert

Tỷ lệ % lấy từ trang chính thức của Linux Foundation ngày 27/12/2026. Phần lab là gợi ý.

## OTCA

[Trang thi](https://training.linuxfoundation.org/certification/opentelemetry-certified-associate-otca/) · [Tài liệu](https://opentelemetry.io/docs/)

- [ ] API và SDK: 46%
- [ ] Collector: 26%
- [ ] Cơ bản observability: 18%
- [ ] Debug pipeline: 10%

**Lab:** Gắn SDK vào một app nhỏ, gửi trace và metric qua Collector (receiver, processor, exporter).

## PCA

[Trang thi](https://training.linuxfoundation.org/certification/prometheus-certified-associate/) · [Tài liệu](https://prometheus.io/docs/)

- [ ] PromQL: 28%
- [ ] Prometheus cơ bản: 20%
- [ ] Observability: 18%
- [ ] Alerting và dashboard: 18%
- [ ] Instrumentation và exporter: 16%

**Lab:** Viết tay 30 câu PromQL (rate, histogram_quantile, sum by) và một alert qua Alertmanager.

## CGOA

[Trang thi](https://training.linuxfoundation.org/certification/certified-gitops-associate-cgoa/) · [Tài liệu](https://opengitops.dev/)

- [ ] Nguyên tắc GitOps: 30%
- [ ] Thuật ngữ: 20%
- [ ] Pattern: 20%
- [ ] Thực hành liên quan: 16%
- [ ] Công cụ: 14%

**Lab:** Thuộc 4 nguyên tắc OpenGitOps; thử sửa tay cluster và xem Argo CD sửa drift.

## CAPA

[Trang thi](https://training.linuxfoundation.org/certification/certified-argo-project-associate-capa/) · [Tài liệu](https://argoproj.github.io/)

- [ ] Workflows: 36%
- [ ] Argo CD: 34%
- [ ] Rollouts: 18%
- [ ] Events: 12%

**Lab:** Một DAG workflow, một app Argo CD có sync wave, một canary rollout, một event kích workflow.

## CNPA

[Trang thi](https://training.linuxfoundation.org/certification/certified-cloud-native-platform-engineering-associate-cnpa/) · [Tài liệu](https://tag-app-delivery.cncf.io/whitepapers/platforms/)

- [ ] Platform engineering cơ bản: 36%
- [ ] Observability, security: 20%
- [ ] Continuous delivery: 16%
- [ ] Platform API: 12%
- [ ] IDP và DevEx: 8%
- [ ] Đo lường: 8%

**Lab:** Đọc Platforms White Paper; ôn DORA metrics và reconciliation loop.

## KCA

[Trang thi](https://training.linuxfoundation.org/certification/kyverno-certified-associate-kca/) · [Tài liệu](https://kyverno.io/docs/)

- [ ] Viết policy: 32%
- [ ] Kyverno cơ bản: 18%
- [ ] Cài đặt, cấu hình: 18%
- [ ] CLI: 12%
- [ ] Áp policy: 10%
- [ ] Quản lý policy: 10%

**Lab:** Viết policy validate, mutate, generate; chạy kyverno apply và kyverno test.

## CBA

[Trang thi](https://training.linuxfoundation.org/certification/certified-backstage-associate-cba/) · [Tài liệu](https://backstage.io/docs/)

- [ ] Tùy biến: 32%
- [ ] Quy trình dev: 24%
- [ ] Hạ tầng: 22%
- [ ] Catalog: 22%

**Lab:** Chạy Backstage local, đăng ký một component, viết một plugin nhỏ.

## CCA

[Trang thi](https://training.linuxfoundation.org/certification/cilium-certified-associate-cca/) · [Tài liệu](https://docs.cilium.io/)

- [ ] Kiến trúc: 20%
- [ ] Network policy: 18%
- [ ] Service mesh: 16%
- [ ] Hubble: 10%
- [ ] Cài đặt: 10%
- [ ] Cluster mesh: 10%
- [ ] eBPF: 10%
- [ ] BGP, external: 6%

**Lab:** Cài Cilium trên kind, viết policy L3/L4/L7, xem flow bằng Hubble.

## ICA

[Trang thi](https://training.linuxfoundation.org/certification/istio-certified-associate-ica/) · [Tài liệu](https://istio.io/latest/docs/)

- [ ] Traffic management: 35%
- [ ] Bảo mật workload: 25%
- [ ] Cài đặt, nâng cấp: 20%
- [ ] Troubleshooting: 20%

**Lab:** Bấm giờ: Gateway, VirtualService, DestinationRule, mTLS, AuthorizationPolicy, istioctl analyze. Có sẵn 18 lab trong [labs/ica](labs/ica/).

## CKNE

[Trang thi](https://training.linuxfoundation.org/certification/certified-kubernetes-network-engineer-ckne/) · [Tài liệu](https://kubernetes.io/docs/concepts/services-networking/)

- [ ] Service và DNS: 25%
- [ ] Bảo mật mạng, policy: 25%
- [ ] Traffic nâng cao: 20%
- [ ] Hạ tầng mạng và CNI: 15%
- [ ] Observability: 15%

**Lab:** Bấm giờ: sửa CoreDNS, Gateway API kèm TLS, NetworkPolicy, egress gateway, bắt gói bằng tcpdump. Có sẵn 19 lab trong [labs/ckne](labs/ckne/).

## LFCS

[Trang thi](https://training.linuxfoundation.org/certification/linux-foundation-certified-sysadmin-lfcs/) · [Tài liệu](https://man7.org/linux/man-pages/)

- [ ] Operations: 25%
- [ ] Networking: 25%
- [ ] Storage: 20%
- [ ] Lệnh cơ bản: 20%
- [ ] User và group: 10%

**Lab:** Trên VM: LVM, fstab, systemd, firewall, SSH, user, cron, git cơ bản. Có sẵn 24 lab trong [labs/lfcs](labs/lfcs/).

## CNPE

[Trang thi](https://training.linuxfoundation.org/certification/certified-cloud-native-platform-engineer-cnpe/) · [Tài liệu](https://kubernetes.io/docs/)

- [ ] GitOps và CD: 25%
- [ ] Platform API, self-service: 25%
- [ ] Observability, vận hành: 20%
- [ ] Kiến trúc: 15%
- [ ] Bảo mật, policy: 15%

**Lab:** Dựng một platform nhỏ: CRD, Argo CD, Prometheus và Kyverno; làm lại từ đầu có bấm giờ. Có sẵn 19 lab trong [labs/cnpe](labs/cnpe/).
