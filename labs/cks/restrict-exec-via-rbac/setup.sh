#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="prod-workloads"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating oncall-viewer Role with excessive pods/exec access (BUG) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: oncall-viewer
  namespace: prod-workloads
rules:
  - apiGroups: [""]
    resources: ["pods", "pods/log"]
    verbs: ["get", "list", "watch"]
  - apiGroups: [""]
    # BUG: pods/exec and pods/attach create access lets anyone in the
    # oncall-team group get an interactive shell into production pods —
    # far more than read-only visibility requires.
    resources: ["pods/exec", "pods/attach"]
    verbs: ["create"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: oncall-viewer-binding
  namespace: prod-workloads
subjects:
  - kind: Group
    name: oncall-team
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: Role
  name: oncall-viewer
  apiGroup: rbac.authorization.k8s.io
EOF

echo "[setup] Lab ready — oncall-team currently has pods/exec access (must be removed)."
