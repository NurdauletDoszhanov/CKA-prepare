#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="release-mgmt"
DEPLOY="web-app"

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
  printf '{"id":"rolling-update-rollback","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: image is rolled back to the known-good tag
image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if [ "$image" = "nginx:1.25-alpine" ]; then
  add_check "image-rolled-back" "true" "Container image is nginx:1.25-alpine"
else
  add_check "image-rolled-back" "false" "Container image is ${image:-<missing>}, expected nginx:1.25-alpine"
fi

# Check 3: replica count is unchanged
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")

if [ "${replicas:-0}" = "3" ]; then
  add_check "replicas-unchanged" "true" "Replica count is still 3"
else
  add_check "replicas-unchanged" "false" "Replica count is ${replicas:-0}, expected 3 (unchanged)"
fi

# Check 4: rollout is complete and all pods are available
available=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.status.availableReplicas}' 2>/dev/null || echo "0")
updated=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.status.updatedReplicas}' 2>/dev/null || echo "0")

if [ "${available:-0}" = "3" ] && [ "${updated:-0}" = "3" ]; then
  add_check "rollout-healthy" "true" "All 3 replicas are updated and available"
else
  add_check "rollout-healthy" "false" "availableReplicas=${available:-0}, updatedReplicas=${updated:-0}, expected 3/3"
fi

printf '{"id":"rolling-update-rollback","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
