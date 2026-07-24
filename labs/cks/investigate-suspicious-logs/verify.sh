#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="auth-service"
POD="login-gateway"
EXPECTED_VALUE="203-0-113-77"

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
  printf '{"id":"investigate-suspicious-logs","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

label_value=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.metadata.labels.incident\.suspicious-ip}' 2>/dev/null || echo "")

if [ "$label_value" = "$EXPECTED_VALUE" ]; then
  add_check "suspicious-ip-labeled" "true" "Pod labeled incident.suspicious-ip=${EXPECTED_VALUE}"
else
  add_check "suspicious-ip-labeled" "false" "Label incident.suspicious-ip is '${label_value:-unset}' (expected ${EXPECTED_VALUE})"
fi

# Sanity: the planted log line is still present in the container logs
log_has_alert=$(kubectl --kubeconfig "$KUBECONFIG" logs "$POD" -n "$NS" 2>/dev/null | grep -c "SECURITY_ALERT" || true)

if [ "${log_has_alert:-0}" -ge 1 ]; then
  add_check "log-line-present" "true" "SECURITY_ALERT log line found in container logs"
else
  add_check "log-line-present" "false" "SECURITY_ALERT log line not found in container logs"
fi

# Container spec must be untouched
image=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].image}' 2>/dev/null || echo "")

if [ "$image" = "busybox:1.36" ]; then
  add_check "container-untouched" "true" "Container spec unchanged (image busybox:1.36)"
else
  add_check "container-untouched" "false" "Container image is ${image:-unset} (expected busybox:1.36 unchanged)"
fi

printf '{"id":"investigate-suspicious-logs","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
