#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="media-cdn"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying asset-server pointed at an unapproved registry/image (BUG) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: asset-server
  namespace: media-cdn
  labels:
    app: asset-server
spec:
  replicas: 1
  selector:
    matchLabels:
      app: asset-server
  template:
    metadata:
      labels:
        app: asset-server
    spec:
      containers:
        - name: nginx
          # BUG: this is an unapproved, unverified third-party image, not
          # the official nginx image from library/nginx.
          image: docker.io/randomuser/nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "[setup] Lab ready — asset-server references an unapproved registry image (will fail to pull until fixed)."
