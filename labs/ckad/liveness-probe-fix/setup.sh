#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="health-check"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying web-app with a misconfigured liveness probe …"
kubectl --kubeconfig "$KUBECONFIG" delete pod web-app -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: web-app
  namespace: health-check
  labels:
    app: web-app
spec:
  containers:
    - name: web
      image: nginx:1.27-alpine
      ports:
        - containerPort: 80
      livenessProbe:
        httpGet:
          path: /status          # BUG: nginx serves on / not /status
          port: 8081               # BUG: container listens on 80 not 8081
        initialDelaySeconds: 5
        periodSeconds: 10
EOF

echo "[setup] Pod seeded. The kubelet will restart it repeatedly (by design)."
