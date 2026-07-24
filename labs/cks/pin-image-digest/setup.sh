#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="storefront"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying catalog-service pinned to the mutable :latest tag (BUG) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog-service
  namespace: storefront
  labels:
    app: catalog-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: catalog-service
  template:
    metadata:
      labels:
        app: catalog-service
    spec:
      containers:
        - name: nginx
          # BUG: :latest is a mutable, floating tag — a supply-chain risk.
          image: nginx:latest
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/catalog-service -n "$NS" --timeout=120s
echo "[setup] Lab ready — catalog-service is pinned to nginx:latest (must use an immutable tag)."
