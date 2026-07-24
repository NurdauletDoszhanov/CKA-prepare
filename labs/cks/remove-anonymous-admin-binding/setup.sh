#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="anon-admin-audit"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Granting cluster-admin to system:anonymous via a lab-specific ClusterRoleBinding (BUG) …"
# BUG: this new, lab-specific ClusterRoleBinding grants cluster-admin to
# system:anonymous — allowing any unauthenticated request full cluster
# access. It does not touch any built-in ClusterRoleBinding/ClusterRole.
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: anon-cluster-admin-binding
subjects:
  - kind: User
    name: system:anonymous
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: cluster-admin
  apiGroup: rbac.authorization.k8s.io
EOF

echo "[setup] Lab ready — system:anonymous currently has cluster-admin (must be removed)."
