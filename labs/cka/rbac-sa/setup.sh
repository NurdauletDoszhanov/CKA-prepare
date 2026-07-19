#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

# Clean previous attempt objects so the lab is idempotent
kubectl --kubeconfig "$KUBECONFIG" delete rolebinding deployer-pod-reader -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete role pod-reader -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete serviceaccount deployer -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Lab ready — candidate must create SA, Role, and RoleBinding."
