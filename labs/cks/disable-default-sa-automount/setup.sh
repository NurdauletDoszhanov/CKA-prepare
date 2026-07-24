#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="billing-svc"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Ensuring default ServiceAccount automount is left unset (BUG: defaults to true) …"
# BUG: automountServiceAccountToken is unset on the default SA, so every pod
# in this namespace that doesn't declare its own SA gets an API token mounted.
kubectl --kubeconfig "$KUBECONFIG" patch serviceaccount default -n "$NS" \
  --type=json -p='[{"op":"remove","path":"/automountServiceAccountToken"}]' >/dev/null 2>&1 || true

echo "[setup] Deploying a sample workload that relies on the default SA …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: billing-worker
  namespace: billing-svc
  labels:
    app: billing-worker
spec:
  replicas: 1
  selector:
    matchLabels:
      app: billing-worker
  template:
    metadata:
      labels:
        app: billing-worker
    spec:
      containers:
        - name: worker
          image: nginx:1.27-alpine
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/billing-worker -n "$NS" --timeout=120s
echo "[setup] Lab ready — default SA in ${NS} still auto-mounts API tokens."
