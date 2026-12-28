DOMAIN=traffic MINUTES=10
TITLE="Route traffic LLM bằng InferencePool"
DOC=https://istio.io/latest/docs/tasks/traffic-management/ingress/gateway-api-inference-extension/
read -rd '' TASK <<'EOF'
The namespace llm runs a model server (pods app=vllm, port 8000, 3 replicas) and an endpoint picker (Service picker, port 9002). The picker sends each request to the best replica, by queue length and cache.
The Gateway ai (class istio, port 80) exists in the same namespace. The Service small (port 80) runs a cheap model.

1. Create the InferencePool vllm for the model server pods, with the endpoint picker.
2. Create the HTTPRoute ai: /v1 goes to the InferencePool, but requests with the header x-tier: cheap go to the Service small.
3. LLM answers are slow. Give the /v1 rule of the pool a request timeout of 300 seconds.

Test: curl http://<gateway address>/v1/completions -d '{"model":"base","prompt":"hi","max_tokens":5}'
EOF
read -rd '' HINT <<'EOF'
Xem cấu trúc: `kubectl explain inferencepool.spec --api-version=inference.networking.k8s.io/v1`.
Trong HTTPRoute, backendRef của pool cần `group: inference.networking.k8s.io` và `kind: InferencePool`. Timeout: `timeouts.request`.
EOF
read -rd '' WHY <<'EOF'
Chia đều (round robin) không hợp với LLM vì mỗi request nặng nhẹ khác nhau. InferencePool hỏi endpoint picker xem pod nào ít hàng chờ và có sẵn cache rồi mới gửi.
InferencePool đứng ở vị trí của Service trong HTTPRoute. Header cụ thể thắng luật chung vì có nhiều điều kiện khớp hơn.
EOF
setup() {
  reset_all; lb_pool
  kubectl apply -f https://github.com/kubernetes-sigs/gateway-api-inference-extension/releases/download/v1.6.2/manifests.yaml
  need_istio --set values.pilot.env.SUPPORT_GATEWAY_API_INFERENCE_EXTENSION=true --set values.pilot.env.ENABLE_GATEWAY_API_INFERENCE_EXTENSION=true
  kubectl -n istio-system set env deploy/istiod SUPPORT_GATEWAY_API_INFERENCE_EXTENSION=true ENABLE_GATEWAY_API_INFERENCE_EXTENSION=true
  kubectl -n istio-system rollout status deploy/istiod --timeout=120s
  new_ns llm; web llm small 1 "small model"
  apply <<'Y'
apiVersion: apps/v1
kind: Deployment
metadata: {name: vllm, namespace: llm}
spec:
  replicas: 3
  selector: {matchLabels: {app: vllm}}
  template:
    metadata: {labels: {app: vllm}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: sim
        image: ghcr.io/llm-d/llm-d-inference-sim:v0.7.1
        args: [--model, base, --port, "8000"]
        ports: [{containerPort: 8000}]
        env:
        - {name: POD_NAME, valueFrom: {fieldRef: {fieldPath: metadata.name}}}
        - {name: NAMESPACE, valueFrom: {fieldRef: {fieldPath: metadata.namespace}}}
        - {name: POD_IP, valueFrom: {fieldRef: {fieldPath: status.podIP}}}
---
apiVersion: v1
kind: ConfigMap
metadata: {name: picker, namespace: llm}
data:
  plugins.yaml: |
    apiVersion: llm-d.ai/v1
    kind: EndpointPickerConfig
    plugins:
    - type: queue-scorer
    - type: kv-cache-utilization-scorer
    - type: prefix-cache-scorer
    schedulingProfiles:
    - name: default
      plugins:
      - {pluginRef: queue-scorer, weight: 2}
      - {pluginRef: kv-cache-utilization-scorer, weight: 2}
      - {pluginRef: prefix-cache-scorer, weight: 3}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: picker, namespace: llm}
rules:
- {apiGroups: [inference.networking.k8s.io, inference.networking.x-k8s.io, llm-d.ai], resources: ["*"], verbs: [get, list, watch]}
- {apiGroups: [""], resources: [pods], verbs: [get, list, watch]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: picker, namespace: llm}
subjects: [{kind: ServiceAccount, name: default, namespace: llm}]
roleRef: {kind: Role, name: picker, apiGroup: rbac.authorization.k8s.io}
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: picker, namespace: llm}
spec:
  selector: {matchLabels: {app: picker}}
  template:
    metadata: {labels: {app: picker}}
    spec:
      containers:
      - name: epp
        image: ghcr.io/llm-d/llm-d-router-endpoint-picker:v1.1.0
        args: [--pool-name, vllm, --pool-namespace, llm, --config-file, /config/plugins.yaml]
        ports: [{containerPort: 9002}, {containerPort: 9003}]
        volumeMounts: [{name: c, mountPath: /config}]
      volumes: [{name: c, configMap: {name: picker}}]
---
apiVersion: v1
kind: Service
metadata: {name: picker, namespace: llm}
spec: {selector: {app: picker}, ports: [{port: 9002, appProtocol: http2}]}
---
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata: {name: picker, namespace: llm}
spec: {host: picker, trafficPolicy: {tls: {mode: SIMPLE, insecureSkipVerify: true}}}
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata: {name: ai, namespace: llm}
spec: {gatewayClassName: istio, listeners: [{name: http, port: 80, protocol: HTTP}]}
Y
  kubectl -n llm rollout status deploy vllm small --timeout=200s
  kubectl -n llm wait --for=condition=Programmed gtw/ai --timeout=90s
}
solve() {
kubectl apply -f - <<'EOF'
apiVersion: inference.networking.k8s.io/v1
kind: InferencePool
metadata:
  name: vllm
  namespace: llm
spec:
  selector:
    matchLabels: {app: vllm}
  targetPorts:
  - number: 8000
  endpointPickerRef:
    name: picker
    port: {number: 9002}
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: ai
  namespace: llm
spec:
  parentRefs:
  - name: ai
  rules:
  - matches:
    - path: {type: PathPrefix, value: /v1}
      headers:
      - {name: x-tier, value: cheap}
    backendRefs:
    - {name: small, port: 80}
  - matches:
    - path: {type: PathPrefix, value: /v1}
    timeouts: {request: 300s}
    backendRefs:
    - group: inference.networking.k8s.io
      kind: InferencePool
      name: vllm
EOF
}
A() { jp '{.status.addresses[0].value}' -n llm gtw ai; }
ask() { curl -s -m 10 "http://$(A)/v1/completions" -H 'Content-Type: application/json' -d '{"model":"base","prompt":"hi","max_tokens":5}' "$@"; }
check() {
  want "InferencePool chọn đúng pod và cổng" is "vllm 8000" jp '{.spec.selector.matchLabels.app} {.spec.targetPorts[0].number}' -n llm inferencepools.inference.networking.k8s.io vllm
  want "Pool dùng endpoint picker" is picker jp '{.spec.endpointPickerRef.name}' -n llm inferencepools.inference.networking.k8s.io vllm
  want "Route trỏ tới InferencePool" has InferencePool jp '{.spec.rules[*].backendRefs[*].kind}' -n llm httproute ai
  WAIT=60 want "Model trả lời qua Gateway" has '"model": *"base"' ask
  want "x-tier: cheap tới model nhỏ" has 'small model' ask -H 'x-tier: cheap'
  want "Timeout 300 giây" has '^(300s|5m|5m0s) *$' jp '{.spec.rules[*].timeouts.request}' -n llm httproute ai
}
