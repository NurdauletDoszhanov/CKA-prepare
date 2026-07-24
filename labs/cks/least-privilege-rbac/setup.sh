#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ci-pipeline"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating ci-runner ServiceAccount …"
kubectl --kubeconfig "$KUBECONFIG" create serviceaccount ci-runner -n "$NS" \
  --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Clearing any previous attempt's namespaced Role/RoleBinding (idempotency) …"
kubectl --kubeconfig "$KUBECONFIG" delete rolebinding ci-runner-binding -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete role ci-runner-role -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Granting ci-runner cluster-admin via a lab-specific ClusterRoleBinding (BUG) …"
# BUG: this new, lab-specific ClusterRoleBinding grants a namespaced CI
# ServiceAccount full cluster-admin — a severe over-privilege. It does not
# touch the built-in cluster-admin ClusterRole itself.
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: ci-runner-admin-binding
subjects:
  - kind: ServiceAccount
    name: ci-runner
    namespace: ${NS}
roleRef:
  kind: ClusterRole
  name: cluster-admin
  apiGroup: rbac.authorization.k8s.io
EOF

echo "[setup] Lab ready — ci-runner currently has cluster-admin (must be restricted to least privilege)."
