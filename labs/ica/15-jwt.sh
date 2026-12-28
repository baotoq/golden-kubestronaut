DOMAIN=security MINUTES=10
TITLE="Bắt buộc JWT và xét quyền theo claim"
DOC=https://istio.io/latest/docs/tasks/security/authorization/authz-jwt/
read -rd '' TASK <<'EOF'
Protect httpbin (port 8000) in the namespace pay with JWT. Tokens are issued by https://auth.example.com.
Files: /work/jwt/jwks.json (public keys), /work/jwt/admin.jwt (claim role=admin), /work/jwt/guest.jwt (claim role=guest).

1. Create the RequestAuthentication jwt for httpbin. Put the content of jwks.json into the policy.
2. Requests without a valid token must be rejected.
3. Everybody with a valid token may call every path, except /headers: only role=admin may call it.

Name the AuthorizationPolicy require-jwt.
Test from the pod client in the namespace pay with the header: Authorization: Bearer <token>
EOF
read -rd '' HINT <<'EOF'
RequestAuthentication dùng `jwtRules.issuer` và `jwtRules.jwks`. Một mình nó không chặn request thiếu token.
Trong AuthorizationPolicy: `requestPrincipals: ["*"]`, `notPaths`, và `when` với `request.auth.claims[role]`.
EOF
read -rd '' WHY <<'EOF'
RequestAuthentication chỉ từ chối token sai (401). Request không có token vẫn lọt, nên cần AuthorizationPolicy với `requestPrincipals` (403).
Hai luật trong cùng một policy là "hoặc": khớp một luật là được qua.
EOF
setup() {
  need_istio; mesh_ns pay; bin pay; client pay; ready pay
  mkdir -p /work/jwt; cd /work/jwt; rm -f *
  openssl genrsa -out key.pem 2048
  b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
  local n r now; n=$(openssl rsa -in key.pem -noout -modulus | cut -d= -f2 | tr 'A-F' 'a-f' | sed 's/../\\x&/g'); now=$(date +%s)
  printf '{"keys":[{"kty":"RSA","kid":"lab","use":"sig","alg":"RS256","e":"AQAB","n":"%s"}]}\n' "$(printf "$n" | b64)" >jwks.json
  for r in admin guest; do
    local h p; h=$(printf '{"alg":"RS256","kid":"lab","typ":"JWT"}' | b64)
    p=$(printf '{"iss":"https://auth.example.com","sub":"%s","role":"%s","iat":%s,"exp":%s}' $r $r "$now" $((now + 604800)) | b64)
    printf '%s.%s.%s' "$h" "$p" "$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -sign key.pem -binary | b64)" >$r.jwt
  done
}
solve() {
kubectl apply -f - <<EOF
apiVersion: security.istio.io/v1
kind: RequestAuthentication
metadata:
  name: jwt
  namespace: pay
spec:
  selector:
    matchLabels: {app: httpbin}
  jwtRules:
  - issuer: https://auth.example.com
    jwks: |
      $(cat /work/jwt/jwks.json)
---
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: require-jwt
  namespace: pay
spec:
  selector:
    matchLabels: {app: httpbin}
  action: ALLOW
  rules:
  - from:
    - source:
        requestPrincipals: ["*"]
    to:
    - operation:
        notPaths: ["/headers"]
  - from:
    - source:
        requestPrincipals: ["*"]
    to:
    - operation:
        paths: ["/headers"]
    when:
    - key: request.auth.claims[role]
      values: ["admin"]
EOF
}
j() { local t=$1; shift; fcode pay client -H "Authorization: Bearer $t" "http://httpbin:8000$1"; }
check() {
  local a g; a=$(cat /work/jwt/admin.jwt); g=$(cat /work/jwt/guest.jwt)
  want "Không có token: 403" is 403 fcode pay client http://httpbin:8000/get
  want "Token sai: 401" is 401 j "bad.token.here" /get
  want "guest gọi /get được" is 200 j "$g" /get
  want "guest gọi /headers bị chặn" is 403 j "$g" /headers
  want "admin gọi /headers được" is 200 j "$a" /headers
}
