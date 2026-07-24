#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="media-cdn"
DEPLOY="asset-server"
REQUIRED_IMAGE="nginx:1.27-alpine"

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
  printf '{"id":"restrict-image-registry","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if [ "$image" = "$REQUIRED_IMAGE" ]; then
  add_check "approved-image" "true" "Image is the approved ${REQUIRED_IMAGE}"
else
  add_check "approved-image" "false" "Image is ${image:-unset} (expected ${REQUIRED_IMAGE})"
fi

if echo "$image" | grep -q "randomuser"; then
  add_check "unapproved-registry-removed" "false" "Image still references unapproved randomuser registry"
else
  add_check "unapproved-registry-removed" "true" "Image no longer references the unapproved registry"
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

printf '{"id":"restrict-image-registry","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
