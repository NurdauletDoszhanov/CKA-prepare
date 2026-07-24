#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="hardened-app"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pod secure-app -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying secure-app without a hardened securityContext …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: secure-app
  namespace: hardened-app
  labels:
    app: secure-app
spec:
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
      # BUG: no securityContext set — container runs as root (UID 0) with
      # privilege escalation allowed, violating the hardening policy.
EOF

echo "[setup] Lab ready — securityContext is missing (by design)."
