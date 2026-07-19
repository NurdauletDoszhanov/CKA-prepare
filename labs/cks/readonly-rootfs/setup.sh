#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="harden-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying unhardened web-harden …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-harden
  namespace: harden-lab
  labels:
    app: web-harden
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-harden
  template:
    metadata:
      labels:
        app: web-harden
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/web-harden -n "$NS" --timeout=120s
echo "[setup] Lab ready — root filesystem is writable (by design)."
