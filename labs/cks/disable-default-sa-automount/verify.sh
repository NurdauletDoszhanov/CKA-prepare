#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="billing-svc"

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

if kubectl --kubeconfig "$KUBECONFIG" get sa default -n "$NS" >/dev/null 2>&1; then
  add_check "sa-exists" "true" "default ServiceAccount exists in $NS"
else
  add_check "sa-exists" "false" "default ServiceAccount not found in $NS"
  printf '{"id":"disable-default-sa-automount","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

automount=$(kubectl --kubeconfig "$KUBECONFIG" get sa default -n "$NS" \
  -o jsonpath='{.automountServiceAccountToken}' 2>/dev/null || echo "")

if [ "$automount" = "false" ]; then
  add_check "automount-disabled" "true" "automountServiceAccountToken is false"
else
  add_check "automount-disabled" "false" "automountServiceAccountToken is ${automount:-unset} (expected false)"
fi

# Sanity: namespace still functional, deployment still present/healthy
if kubectl --kubeconfig "$KUBECONFIG" get deployment billing-worker -n "$NS" >/dev/null 2>&1; then
  ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment billing-worker -n "$NS" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  if [ "${ready:-0}" -ge 1 ]; then
    add_check "workload-healthy" "true" "billing-worker deployment has ${ready} ready replica(s)"
  else
    add_check "workload-healthy" "false" "billing-worker deployment has no ready replicas"
  fi
else
  add_check "workload-healthy" "false" "billing-worker deployment not found"
fi

printf '{"id":"disable-default-sa-automount","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
