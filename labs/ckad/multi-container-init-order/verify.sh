#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="render-pipeline"
POD="render-worker"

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

if kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  add_check "pod-exists" "true" "Pod $POD exists in $NS"
else
  add_check "pod-exists" "false" "Pod $POD not found in $NS"
  printf '{"id":"multi-container-init-order","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check: configMapKeyRef fixed to key "mode"
key_ref=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.containers[] | select(.name=="renderer") | .env[]? | select(.name=="SITE_MODE") | .valueFrom.configMapKeyRef.key // ""' 2>/dev/null || echo "")

if [ "$key_ref" = "mode" ]; then
  add_check "configmap-key-fixed" "true" "SITE_MODE configMapKeyRef.key is 'mode'"
else
  add_check "configmap-key-fixed" "false" "SITE_MODE configMapKeyRef.key is '${key_ref:-<unset>}', expected 'mode'"
fi

# Check: Pod Running and renderer container Ready
phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
renderer_ready=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.status.containerStatuses[]? | select(.name=="renderer") | .ready] | first // false' 2>/dev/null || echo "false")

if [ "$phase" = "Running" ] && [ "$renderer_ready" = "true" ]; then
  add_check "pod-running-ready" "true" "Pod is Running and renderer container is Ready"
else
  add_check "pod-running-ready" "false" "phase=${phase:-Unknown}, renderer ready=${renderer_ready:-false}"
  printf '{"id":"multi-container-init-order","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check: SITE_MODE resolves to production inside the container
site_mode=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$POD" -c renderer -- sh -c 'printf %s "$SITE_MODE"' 2>/dev/null || echo "")

if [ "$site_mode" = "production" ]; then
  add_check "env-value-correct" "true" "SITE_MODE=production inside the renderer container"
else
  add_check "env-value-correct" "false" "SITE_MODE='${site_mode:-<unset>}', expected 'production'"
fi

# Check: ready.flag landed on the shared volume with the right content
flag_content=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$POD" -c renderer -- \
  cat /usr/share/nginx/html/work/ready.flag 2>/dev/null | tr -d '[:space:]' || echo "")

if [ "$flag_content" = "ready" ]; then
  add_check "shared-volume-flag" "true" "ready.flag is present on the shared volume with content 'ready'"
else
  add_check "shared-volume-flag" "false" "ready.flag content is '${flag_content:-<missing>}', expected 'ready'"
fi

printf '{"id":"multi-container-init-order","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
