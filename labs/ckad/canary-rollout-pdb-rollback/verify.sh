#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="release-canary"
DEPLOY="frontend"
PDB="frontend-pdb"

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

if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists in $NS"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"canary-rollout-pdb-rollback","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check: image no longer the broken tag
image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if echo "$image" | grep -q 'nginx' && ! echo "$image" | grep -q 'doesnotexist'; then
  add_check "image-rolled-back" "true" "Image is $image (not the broken tag)"
else
  add_check "image-rolled-back" "false" "Image is ${image:-<unset>}, still on/near the broken tag"
fi

# Check: replicas unchanged and all Ready
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

if [ "${replicas:-0}" = "3" ] && [ "${ready:-0}" = "3" ]; then
  add_check "all-replicas-ready" "true" "3 replicas desired and all 3 are Ready"
else
  add_check "all-replicas-ready" "false" "replicas=${replicas:-0}, readyReplicas=${ready:-0}, expected 3/3"
fi

# Check: rollout strategy tightened
max_unavailable=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.strategy.rollingUpdate.maxUnavailable}' 2>/dev/null || echo "")
max_surge=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.strategy.rollingUpdate.maxSurge}' 2>/dev/null || echo "")

if [ "$max_unavailable" = "0" ] && [ "$max_surge" = "1" ]; then
  add_check "strategy-tightened" "true" "maxUnavailable=0, maxSurge=1"
else
  add_check "strategy-tightened" "false" "maxUnavailable=${max_unavailable:-<unset>}, maxSurge=${max_surge:-<unset>}, expected 0/1"
fi

# Check: PodDisruptionBudget fixed
if kubectl --kubeconfig "$KUBECONFIG" get pdb "$PDB" -n "$NS" >/dev/null 2>&1; then
  min_available=$(kubectl --kubeconfig "$KUBECONFIG" get pdb "$PDB" -n "$NS" \
    -o jsonpath='{.spec.minAvailable}' 2>/dev/null || echo "")
  if [ "$min_available" = "2" ]; then
    add_check "pdb-min-available" "true" "PodDisruptionBudget $PDB minAvailable=2"
  else
    add_check "pdb-min-available" "false" "minAvailable=${min_available:-<unset>}, expected 2"
  fi
else
  add_check "pdb-min-available" "false" "PodDisruptionBudget $PDB not found in $NS"
fi

printf '{"id":"canary-rollout-pdb-rollback","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
