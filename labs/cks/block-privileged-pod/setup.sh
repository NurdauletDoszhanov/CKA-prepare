#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="web-frontend"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying catalog-web with privileged:true and SYS_ADMIN capability (BUG) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog-web
  namespace: web-frontend
  labels:
    app: catalog-web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: catalog-web
  template:
    metadata:
      labels:
        app: catalog-web
    spec:
      containers:
        - name: catalog-web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          securityContext:
            # BUG: privileged mode plus SYS_ADMIN is unnecessary and
            # dangerous for a plain web-serving container.
            privileged: true
            capabilities:
              add: ["SYS_ADMIN"]
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/catalog-web -n "$NS" --timeout=120s
echo "[setup] Lab ready — catalog-web is running privileged with SYS_ADMIN (must be fixed)."
