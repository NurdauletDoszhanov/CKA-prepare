#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="cordon-lab"
NODE="k3d-exam-server-0"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Ensuring node ${NODE} starts schedulable (reset from any previous attempt) …"
kubectl --kubeconfig "$KUBECONFIG" uncordon "$NODE" >/dev/null 2>&1 || true

echo "[setup] Deploying steady-app …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: steady-app
  namespace: cordon-lab
  labels:
    app: steady-app
spec:
  replicas: 3
  selector:
    matchLabels:
      app: steady-app
  template:
    metadata:
      labels:
        app: steady-app
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "[setup] Waiting for steady-app rollout …"
kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/steady-app -n "$NS" --timeout=120s

echo "[setup] Lab ready — node ${NODE} is schedulable, steady-app is Running (by design)."
