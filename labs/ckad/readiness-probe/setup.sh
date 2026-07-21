#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="prod-api"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying health-app with a misconfigured readiness probe …"
kubectl --kubeconfig "$KUBECONFIG" delete pod health-app -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: health-app
  namespace: prod-api
  labels:
    app: health-app
spec:
  containers:
    - name: web
      image: nginx:1.27-alpine
      ports:
        - containerPort: 80
      readinessProbe:
        httpGet:
          path: /healthz          # BUG: nginx serves on / not /healthz
          port: 8080               # BUG: container listens on 80 not 8080
        initialDelaySeconds: 5
        periodSeconds: 10
EOF

echo "[setup] Pod seeded. It will run but never become Ready (by design)."
