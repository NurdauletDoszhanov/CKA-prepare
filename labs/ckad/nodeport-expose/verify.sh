#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="nodeport-lab"
SVC="web-svc"
DEPLOY="web"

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

# Check 1: Service exists
if kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" >/dev/null 2>&1; then
  add_check "service-exists" "true" "Service $SVC exists in $NS"
else
  add_check "service-exists" "false" "Service $SVC not found in $NS"
  printf '{"id":"nodeport-expose","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: targetPort matches the container's actual port (8080)
target_port=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" \
  -o jsonpath='{.spec.ports[0].targetPort}' 2>/dev/null || echo "")
container_port=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].ports[0].containerPort}' 2>/dev/null || echo "")

if [ "$target_port" = "8080" ] && [ "$container_port" = "8080" ]; then
  add_check "target-port-matches" "true" "Service targetPort (8080) matches container port (8080)"
else
  add_check "target-port-matches" "false" "Service targetPort=${target_port:-<unset>}, container containerPort=${container_port:-<unset>}; expected both 8080"
fi

# Check 3: Service type is still NodePort
svc_type=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" \
  -o jsonpath='{.spec.type}' 2>/dev/null || echo "")

if [ "$svc_type" = "NodePort" ]; then
  add_check "service-type-nodeport" "true" "Service type is still NodePort"
else
  add_check "service-type-nodeport" "false" "Service type is ${svc_type:-<unset>}, expected NodePort"
fi

# Check 4: Endpoints are non-empty (proves selector + port both resolve correctly)
endpoint_count=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints "$SVC" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.subsets[]?.addresses[]?] | length' 2>/dev/null || echo "0")

if [ "${endpoint_count:-0}" -ge 1 ] 2>/dev/null; then
  add_check "endpoints-nonempty" "true" "Service has $endpoint_count endpoint address(es)"
else
  add_check "endpoints-nonempty" "false" "Service has no endpoint addresses"
fi

printf '{"id":"nodeport-expose","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
