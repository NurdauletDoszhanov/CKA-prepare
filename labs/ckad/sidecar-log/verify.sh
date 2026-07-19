#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sidecar-lab"
POD="app-pod"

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
  printf '{"id":"sidecar-log","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

count=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[*].name}' 2>/dev/null | wc -w | tr -d ' ')

if [ "${count:-0}" -ge 2 ]; then
  add_check "two-containers" "true" "Pod has ${count} containers"
else
  add_check "two-containers" "false" "Pod has ${count:-0} container(s), expected >= 2"
fi

names=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[*].name}' 2>/dev/null || echo "")

if echo " $names " | grep -q ' log-shipper '; then
  add_check "sidecar-name" "true" "Container log-shipper is present"
else
  add_check "sidecar-name" "false" "Container log-shipper not found (have: $names)"
fi

# Check volume mount for log-shipper
shipper_mount=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.containers[] | select(.name=="log-shipper") | .volumeMounts[]? | select(.name=="applogs") | .mountPath' 2>/dev/null || echo "")

if [ "$shipper_mount" = "/var/log" ]; then
  add_check "sidecar-mount" "true" "log-shipper mounts applogs at /var/log"
else
  add_check "sidecar-mount" "false" "log-shipper mountPath=${shipper_mount:-<missing>}, expected /var/log"
fi

printf '{"id":"sidecar-log","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
