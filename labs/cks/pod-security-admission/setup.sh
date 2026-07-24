#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="secure-checkout"

echo "[setup] Creating namespace ${NS} with restricted Pod Security Standard enforced …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" label namespace "$NS" \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/enforce-version=latest \
  --overwrite

echo "[setup] Removing any previous checkout-worker Pod (idempotency) …"
kubectl --kubeconfig "$KUBECONFIG" delete pod checkout-worker -n "$NS" --ignore-not-found --now >/dev/null 2>&1 || true

echo "[setup] Attempting to apply a non-compliant checkout-worker Pod (expected to be REJECTED by admission) …"
# BUG: this Pod has no securityContext hardening (runs as root, no dropped
# capabilities, no seccomp profile) so the restricted PSA label rejects it
# at creation. This apply is expected to fail — that's the point of the lab.
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF' || true
apiVersion: v1
kind: Pod
metadata:
  name: checkout-worker
  namespace: secure-checkout
spec:
  containers:
    - name: worker
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

echo "[setup] Lab ready — checkout-worker Pod was rejected by 'restricted' admission and must be fixed."
