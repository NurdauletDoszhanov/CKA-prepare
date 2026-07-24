#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="anon-admin-audit"
CRB="anon-cluster-admin-binding"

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

if kubectl --kubeconfig "$KUBECONFIG" get namespace "$NS" >/dev/null 2>&1; then
  add_check "namespace-exists" "true" "Namespace $NS exists"
else
  add_check "namespace-exists" "false" "Namespace $NS not found"
  printf '{"id":"remove-anonymous-admin-binding","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

if kubectl --kubeconfig "$KUBECONFIG" get clusterrolebinding "$CRB" >/dev/null 2>&1; then
  add_check "binding-deleted" "false" "ClusterRoleBinding ${CRB} still exists"
else
  add_check "binding-deleted" "true" "ClusterRoleBinding ${CRB} has been deleted"
fi

anon_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i '*' '*' --as=system:anonymous 2>/dev/null || echo "error")
if [ "$anon_check" = "no" ]; then
  add_check "anonymous-no-admin" "true" "system:anonymous can-i '*' '*' returns no"
else
  add_check "anonymous-no-admin" "false" "system:anonymous can-i '*' '*' returned: ${anon_check}"
fi

anon_pods=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i list pods --all-namespaces --as=system:anonymous 2>/dev/null || echo "error")
if [ "$anon_pods" = "no" ]; then
  add_check "anonymous-no-pod-access" "true" "system:anonymous cannot list pods cluster-wide"
else
  add_check "anonymous-no-pod-access" "false" "system:anonymous can-i list pods --all-namespaces returned: ${anon_pods}"
fi

printf '{"id":"remove-anonymous-admin-binding","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
