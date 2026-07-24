#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="storefront"
DEPLOY="catalog-service"
REQUIRED_IMAGE="nginx:1.27.4-alpine"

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
  printf '{"id":"pin-image-digest","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if [ "$image" = "$REQUIRED_IMAGE" ]; then
  add_check "image-pinned" "true" "Image is pinned to ${REQUIRED_IMAGE}"
else
  add_check "image-pinned" "false" "Image is ${image:-unset} (expected ${REQUIRED_IMAGE})"
fi

if echo "$image" | grep -qiE 'latest|stable'; then
  add_check "no-floating-tag" "false" "Image still references a floating tag: ${image}"
else
  add_check "no-floating-tag" "true" "Image does not use a floating tag"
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

printf '{"id":"pin-image-digest","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
