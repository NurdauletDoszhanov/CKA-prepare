#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="observability-lab"
POD="flaky-api"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  detail=$(printf '%s' "$detail" | sed 's/\\/\\\\/g; s/"/\\"/g')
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
  printf '{"id":"probes-and-crash-forensics","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

pod_json=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null || echo '{}')

# Check: CRASH env fixed to "false"
crash_val=$(echo "$pod_json" | jq -r '.spec.containers[0].env[]? | select(.name=="CRASH") | .value // ""' 2>/dev/null || echo "")

if [ "$crash_val" = "false" ]; then
  add_check "crash-env-fixed" "true" "CRASH is set to false"
else
  add_check "crash-env-fixed" "false" "CRASH is '${crash_val:-<unset>}', expected \"false\""
fi

# Check: startupProbe correct
startup_ok=$(echo "$pod_json" | jq -r '
  .spec.containers[0].startupProbe as $p |
  ($p != null) and
  ($p.exec.command == ["cat","/tmp/healthy"]) and
  ($p.periodSeconds == 2) and
  ($p.failureThreshold == 30)
' 2>/dev/null || echo "false")

if [ "$startup_ok" = "true" ]; then
  add_check "startup-probe" "true" "startupProbe execs cat /tmp/healthy with periodSeconds=2, failureThreshold=30"
else
  add_check "startup-probe" "false" "startupProbe is $(echo "$pod_json" | jq -c '.spec.containers[0].startupProbe' 2>/dev/null)"
fi

# Check: readinessProbe correct
readiness_ok=$(echo "$pod_json" | jq -r '
  .spec.containers[0].readinessProbe as $p |
  ($p != null) and
  ($p.exec.command == ["cat","/tmp/healthy"]) and
  ($p.periodSeconds == 5)
' 2>/dev/null || echo "false")

if [ "$readiness_ok" = "true" ]; then
  add_check "readiness-probe" "true" "readinessProbe execs cat /tmp/healthy with periodSeconds=5"
else
  add_check "readiness-probe" "false" "readinessProbe is $(echo "$pod_json" | jq -c '.spec.containers[0].readinessProbe' 2>/dev/null)"
fi

# Check: livenessProbe correct
liveness_ok=$(echo "$pod_json" | jq -r '
  .spec.containers[0].livenessProbe as $p |
  ($p != null) and
  ($p.exec.command == ["cat","/tmp/healthy"]) and
  ($p.periodSeconds == 10) and
  ($p.failureThreshold == 3)
' 2>/dev/null || echo "false")

if [ "$liveness_ok" = "true" ]; then
  add_check "liveness-probe" "true" "livenessProbe execs cat /tmp/healthy with periodSeconds=10, failureThreshold=3"
else
  add_check "liveness-probe" "false" "livenessProbe is $(echo "$pod_json" | jq -c '.spec.containers[0].livenessProbe' 2>/dev/null)"
fi

# Check: Pod is actually Running and Ready, not crash-looping
phase=$(echo "$pod_json" | jq -r '.status.phase // ""')
ready=$(echo "$pod_json" | jq -r '[.status.containerStatuses[]? | .ready] | first // false')
waiting_reason=$(echo "$pod_json" | jq -r '.status.containerStatuses[0].state.waiting.reason // ""')

if [ "$phase" = "Running" ] && [ "$ready" = "true" ] && [ "$waiting_reason" != "CrashLoopBackOff" ]; then
  add_check "pod-stable" "true" "Pod is Running and Ready, not crash-looping"
else
  add_check "pod-stable" "false" "phase=${phase:-Unknown}, ready=${ready:-false}, waiting_reason=${waiting_reason:-none}"
fi

printf '{"id":"probes-and-crash-forensics","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
