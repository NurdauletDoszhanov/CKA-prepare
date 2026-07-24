#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="web-tier"
STS="web"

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

# Check 1: StatefulSet exists
if kubectl --kubeconfig "$KUBECONFIG" get statefulset "$STS" -n "$NS" >/dev/null 2>&1; then
  add_check "statefulset-exists" "true" "StatefulSet $STS exists in $NS"
else
  add_check "statefulset-exists" "false" "StatefulSet $STS not found in $NS"
  printf '{"id":"stateful-app-basics","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: serviceName matches the headless Service "web"
svc_name=$(kubectl --kubeconfig "$KUBECONFIG" get statefulset "$STS" -n "$NS" \
  -o jsonpath='{.spec.serviceName}' 2>/dev/null || echo "")

if [ "$svc_name" = "web" ]; then
  add_check "service-name-correct" "true" "spec.serviceName is web"
else
  add_check "service-name-correct" "false" "spec.serviceName is ${svc_name:-<unset>}, expected web"
fi

# Check 3: replicas is 3
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get statefulset "$STS" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")

if [ "${replicas:-0}" = "3" ]; then
  add_check "replicas-correct" "true" "spec.replicas is 3"
else
  add_check "replicas-correct" "false" "spec.replicas is ${replicas:-0}, expected 3"
fi

# Check 4: pods web-0, web-1, web-2 all Running with stable ordinal names
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get statefulset "$STS" -n "$NS" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

pod0_phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod web-0 -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
pod1_phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod web-1 -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
pod2_phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod web-2 -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [ "${ready_replicas:-0}" = "3" ] && [ "$pod0_phase" = "Running" ] && [ "$pod1_phase" = "Running" ] && [ "$pod2_phase" = "Running" ]; then
  add_check "pods-stable-identity" "true" "Pods web-0, web-1, web-2 are all Running"
else
  add_check "pods-stable-identity" "false" "Expected web-0/web-1/web-2 Running, got phases: ${pod0_phase:-<missing>}/${pod1_phase:-<missing>}/${pod2_phase:-<missing>} (readyReplicas=${ready_replicas:-0})"
fi

printf '{"id":"stateful-app-basics","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
