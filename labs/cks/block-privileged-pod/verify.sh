#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="web-frontend"
DEPLOY="catalog-web"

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
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found"
  printf '{"id":"block-privileged-pod","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

dep_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null || echo "{}")
privileged=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].securityContext.privileged // false')

if [ "$privileged" = "false" ]; then
  add_check "not-privileged" "true" "privileged is false/unset"
else
  add_check "not-privileged" "false" "privileged is ${privileged} (expected false/unset)"
fi

has_sysadmin=$(printf '%s' "$dep_json" | jq -r '[.spec.template.spec.containers[0].securityContext.capabilities.add[]? ] | index("SYS_ADMIN") != null')

if [ "$has_sysadmin" = "false" ]; then
  add_check "no-sys-admin-cap" "true" "SYS_ADMIN capability not added"
else
  add_check "no-sys-admin-cap" "false" "SYS_ADMIN capability is still added"
fi

if kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/"$DEPLOY" -n "$NS" --timeout=90s >/dev/null 2>&1; then
  ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  desired=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
  if [ "${ready:-0}" -ge 1 ] && [ "${ready:-0}" -ge "${desired:-1}" ]; then
    add_check "rollout-ready" "true" "Deployment rolled out with ${ready}/${desired} ready replica(s)"
  else
    add_check "rollout-ready" "false" "Deployment not fully ready (${ready:-0}/${desired:-0})"
  fi
else
  add_check "rollout-ready" "false" "Deployment rollout did not become ready within timeout"
fi

printf '{"id":"block-privileged-pod","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
