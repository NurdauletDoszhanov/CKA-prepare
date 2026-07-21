#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="prod-api"
POD="health-app"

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
  add_check "pod-exists" "true" "Pod $POD exists in namespace $NS"
else
  add_check "pod-exists" "false" "Pod $POD not found in namespace $NS"
  printf '{"id":"readiness-probe","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: readinessProbe path/port are correct
probe_path=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].readinessProbe.httpGet.path}' 2>/dev/null || echo "")
probe_port=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].readinessProbe.httpGet.port}' 2>/dev/null || echo "")

if [ "$probe_path" = "/" ] && [ "$probe_port" = "80" ]; then
  add_check "probe-target-correct" "true" "Readiness probe targets / on port 80"
else
  add_check "probe-target-correct" "false" "Readiness probe targets ${probe_path:-<unset>} on port ${probe_port:-<unset>}, expected / on 80"
fi

# Check 3: initialDelaySeconds and periodSeconds are correct
initial_delay=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].readinessProbe.initialDelaySeconds}' 2>/dev/null || echo "")
period=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].readinessProbe.periodSeconds}' 2>/dev/null || echo "")

if [ "$initial_delay" = "5" ] && [ "$period" = "10" ]; then
  add_check "probe-timing-correct" "true" "Readiness probe has initialDelaySeconds=5 and periodSeconds=10"
else
  add_check "probe-timing-correct" "false" "Readiness probe timing is initialDelaySeconds=${initial_delay:-<unset>}, periodSeconds=${period:-<unset>}"
fi

# Check 4: Pod is actually Ready
container_ready=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null || echo "false")

if [ "$container_ready" = "true" ]; then
  add_check "pod-ready" "true" "Pod $POD is passing its readiness check"
else
  add_check "pod-ready" "false" "Pod $POD is not Ready"
fi

printf '{"id":"readiness-probe","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
