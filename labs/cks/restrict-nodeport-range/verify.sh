#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="payments-internal"
SVC="ledger-api-svc"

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

if kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" >/dev/null 2>&1; then
  add_check "service-exists" "true" "Service $SVC exists"
else
  add_check "service-exists" "false" "Service $SVC not found"
  printf '{"id":"restrict-nodeport-range","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

svc_type=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" \
  -o jsonpath='{.spec.type}' 2>/dev/null || echo "")

if [ "$svc_type" = "ClusterIP" ]; then
  add_check "service-type-clusterip" "true" "Service type is ClusterIP"
else
  add_check "service-type-clusterip" "false" "Service type is ${svc_type:-unset} (expected ClusterIP)"
fi

nodeports=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.spec.ports[]?.nodePort // empty] | length' 2>/dev/null || echo "1")

if [ "$nodeports" = "0" ]; then
  add_check "no-nodeport-assigned" "true" "No nodePort values remain on the Service"
else
  add_check "no-nodeport-assigned" "false" "Service still has ${nodeports} nodePort(s) assigned"
fi

endpoints=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints "$SVC" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.subsets[]?.addresses[]?.ip // empty] | length' 2>/dev/null || echo "0")

if [ "${endpoints:-0}" -ge 1 ]; then
  add_check "endpoints-populated" "true" "Service has ${endpoints} endpoint(s), backend still reachable in-cluster"
else
  add_check "endpoints-populated" "false" "Service has no endpoints — backend not reachable"
fi

printf '{"id":"restrict-nodeport-range","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
