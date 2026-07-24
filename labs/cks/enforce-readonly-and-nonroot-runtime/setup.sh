#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="legacy-app"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying legacy-web with no runtime hardening (BUG: root, writable rootfs, no dropped caps, no resource limits) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: legacy-web
  namespace: legacy-app
  labels:
    app: legacy-web
spec:
  replicas: 1
  selector:
    matchLabels:
      app: legacy-web
  template:
    metadata:
      labels:
        app: legacy-web
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          # BUG: no securityContext (runs as root, writable rootfs, all
          # default capabilities retained) and no resources set at all.
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/legacy-web -n "$NS" --timeout=120s
echo "[setup] Lab ready — legacy-web has no runtime security hardening applied."
