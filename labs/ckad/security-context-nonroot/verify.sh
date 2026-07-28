#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="hardened-app"
POD="secure-app"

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
  printf '{"id":"security-context-nonroot","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Fetch the effective securityContext, falling back from container-level to pod-level
sc_json=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null || echo '{}')

run_as_user=$(echo "$sc_json" | jq -r '.spec.containers[0].securityContext.runAsUser // .spec.securityContext.runAsUser // empty' 2>/dev/null || echo "")
run_as_nonroot=$(echo "$sc_json" | jq -r '.spec.containers[0].securityContext.runAsNonRoot // .spec.securityContext.runAsNonRoot // empty' 2>/dev/null || echo "")
allow_priv_esc=$(echo "$sc_json" | jq -r 'if (.spec.containers[0].securityContext | has("allowPrivilegeEscalation")) then .spec.containers[0].securityContext.allowPrivilegeEscalation else empty end' 2>/dev/null || echo "")

# Check 2: runAsUser is 1000
if [ "$run_as_user" = "1000" ]; then
  add_check "runs-as-uid-1000" "true" "Container runs as UID 1000"
else
  add_check "runs-as-uid-1000" "false" "runAsUser=${run_as_user:-<unset>}, expected 1000"
fi

# Check 3: runAsNonRoot is true
if [ "$run_as_nonroot" = "true" ]; then
  add_check "run-as-nonroot-true" "true" "runAsNonRoot is true"
else
  add_check "run-as-nonroot-true" "false" "runAsNonRoot=${run_as_nonroot:-<unset>}, expected true"
fi

# Check 4: allowPrivilegeEscalation is false
if [ "$allow_priv_esc" = "false" ]; then
  add_check "privilege-escalation-disabled" "true" "allowPrivilegeEscalation is false"
else
  add_check "privilege-escalation-disabled" "false" "allowPrivilegeEscalation=${allow_priv_esc:-<unset>}, expected false"
fi

# Check 5: Pod is actually Running
phase=$(echo "$sc_json" | jq -r '.status.phase // empty' 2>/dev/null || echo "")

if [ "$phase" = "Running" ]; then
  add_check "pod-running" "true" "Pod $POD is Running"
else
  add_check "pod-running" "false" "Pod $POD phase is ${phase:-<unknown>}, expected Running"
fi

printf '{"id":"security-context-nonroot","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
