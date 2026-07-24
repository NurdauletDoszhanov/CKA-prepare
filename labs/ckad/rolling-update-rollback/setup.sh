#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="release-mgmt"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete deployment web-app -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying web-app at the known-good image (revision 1) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-app
  namespace: release-mgmt
  labels:
    app: web-app
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web-app
  template:
    metadata:
      labels:
        app: web-app
    spec:
      containers:
        - name: web
          image: nginx:1.25-alpine
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/web-app -n "$NS" --timeout=120s

echo "[setup] Rolling out a broken image (revision 2) to simulate a bad release …"
kubectl --kubeconfig "$KUBECONFIG" set image deployment/web-app web=nginx:1.25-alpine-broken -n "$NS"

# Give the rollout a moment to start creating the broken ReplicaSet, but do not
# wait for completion — it will never succeed (by design).
sleep 5

echo "[setup] Lab ready — web-app is now stuck on a bad image tag (by design)."
