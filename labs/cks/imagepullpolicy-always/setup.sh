#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="content-api"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying feed-service on a floating tag with default pull policy (BUG) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: feed-service
  namespace: content-api
  labels:
    app: feed-service
spec:
  replicas: 1
  selector:
    matchLabels:
      app: feed-service
  template:
    metadata:
      labels:
        app: feed-service
    spec:
      containers:
        - name: nginx
          # BUG: floating :stable tag with no explicit imagePullPolicy
          # (defaults to IfNotPresent) — nodes may keep running a stale
          # cached image instead of re-verifying against the registry.
          image: nginx:stable
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/feed-service -n "$NS" --timeout=120s
echo "[setup] Lab ready — feed-service uses nginx:stable with imagePullPolicy unset."
