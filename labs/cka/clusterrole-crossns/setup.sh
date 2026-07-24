#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-cross"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Resetting any cluster-scoped RBAC objects from a previous attempt …"
kubectl --kubeconfig "$KUBECONFIG" delete clusterrolebinding log-reader-global-binding --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete clusterrole pod-reader-global --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Creating ServiceAccount log-reader …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ServiceAccount
metadata:
  name: log-reader
  namespace: rbac-cross
EOF

echo "[setup] Creating namespace-scoped Role/RoleBinding (insufficient — only covers rbac-cross) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: pod-reader-local
  namespace: rbac-cross
rules:
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "list", "watch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: log-reader-local-binding
  namespace: rbac-cross
subjects:
  - kind: ServiceAccount
    name: log-reader
    namespace: rbac-cross
roleRef:
  kind: Role
  name: pod-reader-local
  apiGroup: rbac.authorization.k8s.io
# ← BUG: this only grants access inside rbac-cross, not cluster-wide
EOF

echo "[setup] Lab ready — log-reader SA cannot list pods outside rbac-cross yet (by design)."
