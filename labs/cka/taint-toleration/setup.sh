#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="hr-app"
NODE="k3d-exam-server-0"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Tainting node ${NODE} …"
# Taint node with tier=backend:NoSchedule
kubectl --kubeconfig "$KUBECONFIG" taint nodes "$NODE" tier=backend:NoSchedule --overwrite

echo "[setup] Deploying backend-app without tolerations …"
kubectl --kubeconfig "$KUBECONFIG" delete deployment backend-app -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backend-app
  namespace: hr-app
  labels:
    app: backend-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: backend-app
  template:
    metadata:
      labels:
        app: backend-app
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "[setup] Deployment seeded. Pods will remain Pending until toleration is added (by design)."
