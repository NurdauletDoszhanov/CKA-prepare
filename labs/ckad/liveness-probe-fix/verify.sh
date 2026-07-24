#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="health-check"
POD="web-app"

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

# Check 1: Pod exists
if kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  add_check "pod-exists" "true" "Pod $POD exists in $NS"
else
  add_check "pod-exists" "false" "Pod $POD not found in $NS"
  printf '{"id":"liveness-probe-fix","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: livenessProbe path/port are correct
probe_path=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].livenessProbe.httpGet.path}' 2>/dev/null || echo "")
probe_port=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].livenessProbe.httpGet.port}' 2>/dev/null || echo "")

if [ "$probe_path" = "/" ] && [ "$probe_port" = "80" ]; then
  add_check "probe-target-correct" "true" "livenessProbe targets / on port 80"
else
  add_check "probe-target-correct" "false" "livenessProbe targets ${probe_path:-<unset>} on port ${probe_port:-<unset>}, expected / on 80"
fi

# Check 3: probe timing is correct
initial_delay=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].livenessProbe.initialDelaySeconds}' 2>/dev/null || echo "")
period=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].livenessProbe.periodSeconds}' 2>/dev/null || echo "")

if [ "$initial_delay" = "5" ] && [ "$period" = "10" ]; then
  add_check "probe-timing-correct" "true" "livenessProbe has initialDelaySeconds=5 and periodSeconds=10"
else
  add_check "probe-timing-correct" "false" "livenessProbe timing is initialDelaySeconds=${initial_delay:-<unset>}, periodSeconds=${period:-<unset>}"
fi

# Check 4: container is Running, Ready, and not endlessly restarting
ready=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null || echo "false")
restarts=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>/dev/null || echo "0")

if [ "$ready" = "true" ] && [ "${restarts:-0}" -lt 3 ] 2>/dev/null; then
  add_check "pod-stable" "true" "Pod $POD is Ready with a low restart count ($restarts)"
else
  add_check "pod-stable" "false" "Pod $POD ready=${ready:-false}, restartCount=${restarts:-0}"
fi

printf '{"id":"liveness-probe-fix","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
