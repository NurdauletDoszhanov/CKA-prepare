#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="content-api"
DEPLOY="feed-service"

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
  printf '{"id":"imagepullpolicy-always","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

pull_policy=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].imagePullPolicy}' 2>/dev/null || echo "")

if [ "$pull_policy" = "Always" ]; then
  add_check "pull-policy-always" "true" "imagePullPolicy is Always"
else
  add_check "pull-policy-always" "false" "imagePullPolicy is ${pull_policy:-unset} (expected Always)"
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if [ "$image" = "nginx:stable" ]; then
  add_check "tag-unchanged" "true" "Image tag nginx:stable unchanged"
else
  add_check "tag-unchanged" "false" "Image is ${image:-unset} (expected nginx:stable unchanged)"
fi

if kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/"$DEPLOY" -n "$NS" --timeout=90s >/dev/null 2>&1; then
  ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  if [ "${ready:-0}" -ge 1 ]; then
    add_check "pod-running" "true" "Deployment has ${ready} ready replica(s)"
  else
    add_check "pod-running" "false" "Deployment has no ready replicas"
  fi
else
  add_check "pod-running" "false" "Deployment rollout did not become ready within timeout"
fi

printf '{"id":"imagepullpolicy-always","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
