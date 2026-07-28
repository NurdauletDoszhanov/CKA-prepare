#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating ServiceAccount deploy-bot …"
kubectl --kubeconfig "$KUBECONFIG" create serviceaccount deploy-bot -n "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating under-scoped Role workload-reader (BUG: only 'get pods') …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: workload-reader
  namespace: rbac-lab
rules:
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get"]
EOF

echo "[setup] Creating RoleBinding deploy-bot-binding (BUG: subject is 'default', not 'deploy-bot') …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: deploy-bot-binding
  namespace: rbac-lab
subjects:
  - kind: ServiceAccount
    name: default
    namespace: rbac-lab
roleRef:
  kind: Role
  name: workload-reader
  apiGroup: rbac.authorization.k8s.io
EOF

echo "[setup] Creating leftover ClusterRoleBinding legacy-full-access granting cluster-admin (BUG: must be removed) …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: legacy-full-access
subjects:
  - kind: ServiceAccount
    name: deploy-bot
    namespace: rbac-lab
roleRef:
  kind: ClusterRole
  name: cluster-admin
  apiGroup: rbac.authorization.k8s.io
EOF

echo "[setup] Lab ready — deploy-bot currently has cluster-admin (via the stray binding) but the intended namespaced Role/RoleBinding are both broken."
