#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="image-fix"
DEPLOY="webshop"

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
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"deployment-image-pull-error","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Image tag was changed away from the broken one
image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if [ -n "$image" ] && [ "$image" != "nginx:1.99-does-not-exist" ]; then
  add_check "image-fixed" "true" "Container image is now '$image'"
else
  add_check "image-fixed" "false" "Container image is still '${image:-<unset>}'"
fi

# Check 3: No pods stuck in ImagePullBackOff / ErrImagePull
bad_waiting=$(kubectl --kubeconfig "$KUBECONFIG" get pods -n "$NS" -l app=webshop -o json 2>/dev/null \
  | jq -r '[.items[]?.status.containerStatuses[]?.state.waiting.reason // empty] | map(select(. == "ImagePullBackOff" or . == "ErrImagePull")) | length' 2>/dev/null || echo "0")
bad_waiting=${bad_waiting:-0}

if [ "$bad_waiting" -eq 0 ]; then
  add_check "no-pull-error" "true" "No pods stuck in ImagePullBackOff/ErrImagePull"
else
  add_check "no-pull-error" "false" "$bad_waiting pod(s) still stuck in ImagePullBackOff/ErrImagePull"
fi

# Check 4: Deployment is Available with all replicas ready
avail=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.availableReplicas}' 2>/dev/null || echo "0")
desired=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
avail=${avail:-0}
desired=${desired:-0}

if [ "$avail" -gt 0 ] && [ "$avail" -eq "$desired" ]; then
  add_check "deployment-available" "true" "Deployment is Available with $avail/$desired replicas ready"
else
  add_check "deployment-available" "false" "Deployment not fully Available ($avail/$desired replicas ready)"
fi

printf '{"id":"deployment-image-pull-error","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
