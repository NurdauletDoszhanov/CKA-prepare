#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sa-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pod app-runner-pod -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying app-runner-pod on the default ServiceAccount with automount left on …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: app-runner-pod
  namespace: sa-lab
  labels:
    app: app-runner-pod
spec:
  # BUG: no dedicated ServiceAccount, automount left at the default (true)
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

echo "[setup] Lab ready — Pod uses 'default' SA with token automount on (by design). ServiceAccount app-runner does not exist yet."
