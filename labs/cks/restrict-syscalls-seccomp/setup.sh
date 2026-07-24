#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="edge-proxy"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Removing any previous proxy-worker Pod (idempotency) …"
kubectl --kubeconfig "$KUBECONFIG" delete pod proxy-worker -n "$NS" --ignore-not-found --now >/dev/null 2>&1 || true

echo "[setup] Deploying proxy-worker with no seccomp profile (BUG: implicit Unconfined) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: proxy-worker
  namespace: edge-proxy
  labels:
    app: proxy-worker
spec:
  # BUG: no securityContext.seccompProfile set, so the container runtime
  # falls back to Unconfined (all syscalls allowed).
  containers:
    - name: proxy
      image: nginx:1.27-alpine
EOF

kubectl --kubeconfig "$KUBECONFIG" wait --for=condition=Ready pod/proxy-worker -n "$NS" --timeout=60s || true
echo "[setup] Lab ready — proxy-worker is running Unconfined (no seccomp profile)."
