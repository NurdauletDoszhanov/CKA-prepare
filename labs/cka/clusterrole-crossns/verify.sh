#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-cross"
SA="log-reader"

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

# Check 1: ServiceAccount exists
if kubectl --kubeconfig "$KUBECONFIG" get sa "$SA" -n "$NS" >/dev/null 2>&1; then
  add_check "serviceaccount-exists" "true" "ServiceAccount $SA exists in $NS"
else
  add_check "serviceaccount-exists" "false" "ServiceAccount $SA not found in $NS"
  printf '{"id":"clusterrole-crossns","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

USER_STR="system:serviceaccount:${NS}:${SA}"

# Check 2: can list pods across all namespaces
if [ "$(kubectl --kubeconfig "$KUBECONFIG" auth can-i list pods --as="$USER_STR" --all-namespaces 2>/dev/null)" = "yes" ]; then
  add_check "can-list-all-ns" "true" "$SA can list pods across all namespaces"
else
  add_check "can-list-all-ns" "false" "$SA cannot list pods across all namespaces"
fi

# Check 3: can get pods across all namespaces
if [ "$(kubectl --kubeconfig "$KUBECONFIG" auth can-i get pods --as="$USER_STR" --all-namespaces 2>/dev/null)" = "yes" ]; then
  add_check "can-get-all-ns" "true" "$SA can get pods across all namespaces"
else
  add_check "can-get-all-ns" "false" "$SA cannot get pods across all namespaces"
fi

# Check 4: can watch pods across all namespaces
if [ "$(kubectl --kubeconfig "$KUBECONFIG" auth can-i watch pods --as="$USER_STR" --all-namespaces 2>/dev/null)" = "yes" ]; then
  add_check "can-watch-all-ns" "true" "$SA can watch pods across all namespaces"
else
  add_check "can-watch-all-ns" "false" "$SA cannot watch pods across all namespaces"
fi

printf '{"id":"clusterrole-crossns","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
