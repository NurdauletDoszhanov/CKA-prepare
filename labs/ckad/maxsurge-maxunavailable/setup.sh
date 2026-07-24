#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rollout-tuning"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete deployment web -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying web with a risky rollout strategy …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: rollout-tuning
  labels:
    app: web
spec:
  replicas: 4
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 100%  # BUG: could take all pods down during a rollout
      maxSurge: 0%           # BUG: no replacement pod created before old ones die
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/web -n "$NS" --timeout=120s

echo "[setup] Lab ready — rollout strategy is unsafe (by design)."
