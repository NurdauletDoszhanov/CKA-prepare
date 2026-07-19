#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="harden-lab"
DEPLOY="web-harden"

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
  printf '{"id":"readonly-rootfs","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

ro=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem}' 2>/dev/null || echo "")

if [ "$ro" = "true" ]; then
  add_check "readonly-rootfs" "true" "readOnlyRootFilesystem is true"
else
  add_check "readonly-rootfs" "false" "readOnlyRootFilesystem is ${ro:-false/unset}"
fi

mounts=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.template.spec.containers[0].volumeMounts[]? | "\(.name):\(.mountPath)"' 2>/dev/null || echo "")

if echo "$mounts" | grep -q 'cache:/var/cache/nginx'; then
  add_check "cache-mount" "true" "cache volume mounted at /var/cache/nginx"
else
  add_check "cache-mount" "false" "Missing cache -> /var/cache/nginx mount"
fi

if echo "$mounts" | grep -q 'run:/var/run'; then
  add_check "run-mount" "true" "run volume mounted at /var/run"
else
  add_check "run-mount" "false" "Missing run -> /var/run mount"
fi

if kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/"$DEPLOY" -n "$NS" --timeout=60s >/dev/null 2>&1; then
  ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  desired=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
  if [ "${ready:-0}" -ge 1 ] && [ "${ready:-0}" -ge "${desired:-1}" ]; then
    add_check "rollout-ready" "true" "Deployment rolled out with ${ready}/${desired} ready replica(s)"
  else
    add_check "rollout-ready" "false" "Deployment not ready (${ready:-0}/${desired:-0} replicas)"
  fi
else
  add_check "rollout-ready" "false" "Deployment rollout did not become ready within timeout"
fi

printf '{"id":"readonly-rootfs","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
