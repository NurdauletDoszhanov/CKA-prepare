#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="config-lab"
POD="config-pod"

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
  add_check "pod-exists" "true" "Pod $POD exists"
else
  add_check "pod-exists" "false" "Pod $POD not found"
  printf '{"id":"configmap-env","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].image}' 2>/dev/null || echo "")

if echo "$image" | grep -q 'busybox'; then
  add_check "image" "true" "Pod uses busybox image ($image)"
else
  add_check "image" "false" "Image is ${image:-<missing>}, expected busybox"
fi

cm_ref=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].envFrom[0].configMapRef.name}' 2>/dev/null || echo "")

if [ "$cm_ref" = "app-config" ]; then
  add_check "envfrom-configmap" "true" "envFrom references ConfigMap app-config"
else
  add_check "envfrom-configmap" "false" "configMapRef=${cm_ref:-<missing>}, expected app-config"
fi

phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [ "$phase" = "Running" ]; then
  add_check "pod-running" "true" "Pod is Running"
else
  add_check "pod-running" "false" "Pod phase is ${phase:-Unknown}, expected Running"
  printf '{"id":"configmap-env","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

app_color=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$POD" -- sh -c 'printf %s "$APP_COLOR"' 2>/dev/null || echo "")
app_mode=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$POD" -- sh -c 'printf %s "$APP_MODE"' 2>/dev/null || echo "")

if [ "$app_color" = "blue" ] && [ "$app_mode" = "production" ]; then
  add_check "env-values" "true" "APP_COLOR=blue and APP_MODE=production are set in the container"
else
  add_check "env-values" "false" "APP_COLOR=${app_color:-<unset>} APP_MODE=${app_mode:-<unset>}, expected blue/production"
fi

printf '{"id":"configmap-env","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
