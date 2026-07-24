#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ci-pipeline"
SA="system:serviceaccount:${NS}:ci-runner"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  checks=$(printf '%s' "$checks" | sed "s/]$//")
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

if kubectl --kubeconfig "$KUBECONFIG" get sa ci-runner -n "$NS" >/dev/null 2>&1; then
  add_check "sa-exists" "true" "ci-runner ServiceAccount exists"
else
  add_check "sa-exists" "false" "ci-runner ServiceAccount not found"
  printf '{"id":"least-privilege-rbac","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

admin_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i '*' '*' --all-namespaces \
  --as="$SA" 2>/dev/null || echo "error")

if [ "$admin_check" = "no" ]; then
  add_check "no-cluster-admin" "true" "ci-runner no longer has cluster-admin (can-i '*' '*' --all-namespaces = no)"
else
  add_check "no-cluster-admin" "false" "ci-runner still has broad/cluster-admin access (can-i returned: ${admin_check})"
fi

crb_gone=$(kubectl --kubeconfig "$KUBECONFIG" get clusterrolebinding ci-runner-admin-binding >/dev/null 2>&1 && echo "present" || echo "absent")
if [ "$crb_gone" = "absent" ]; then
  add_check "admin-binding-removed" "true" "ClusterRoleBinding ci-runner-admin-binding has been deleted"
else
  add_check "admin-binding-removed" "false" "ClusterRoleBinding ci-runner-admin-binding still exists"
fi

pods_ok=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i list pods -n "$NS" --as="$SA" 2>/dev/null || echo "no")
deploy_ok=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i list deployments -n "$NS" --as="$SA" 2>/dev/null || echo "no")

if [ "$pods_ok" = "yes" ] && [ "$deploy_ok" = "yes" ]; then
  add_check "least-privilege-granted" "true" "ci-runner can list pods and deployments in ${NS}"
else
  add_check "least-privilege-granted" "false" "ci-runner missing read access (pods=${pods_ok}, deployments=${deploy_ok})"
fi

printf '{"id":"least-privilege-rbac","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
