#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rollout-tuning"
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

# Check 1: Deployment exists
if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists in $NS"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"maxsurge-maxunavailable","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: maxUnavailable is literally 1
max_unavailable=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.strategy.rollingUpdate.maxUnavailable}' 2>/dev/null || echo "")

if [ "$max_unavailable" = "1" ]; then
  add_check "max-unavailable-correct" "true" "maxUnavailable is 1"
else
  add_check "max-unavailable-correct" "false" "maxUnavailable is ${max_unavailable:-<unset>}, expected 1"
fi

# Check 3: maxSurge is literally 1
max_surge=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.strategy.rollingUpdate.maxSurge}' 2>/dev/null || echo "")

if [ "$max_surge" = "1" ]; then
  add_check "max-surge-correct" "true" "maxSurge is 1"
else
  add_check "max-surge-correct" "false" "maxSurge is ${max_surge:-<unset>}, expected 1"
fi

# Check 4: replica count unchanged and Deployment healthy
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

if [ "${replicas:-0}" = "4" ] && [ "${ready:-0}" = "4" ]; then
  add_check "deployment-healthy" "true" "Replicas unchanged at 4 and all 4 are ready"
else
  add_check "deployment-healthy" "false" "replicas=${replicas:-0}, readyReplicas=${ready:-0}, expected 4/4"
fi

printf '{"id":"maxsurge-maxunavailable","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
