#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sched-fail"
DEPLOY="web-front"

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

# Check 1: Deployment exists
if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"pod-scheduling-failure","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Requests were reduced from the original unschedulable values
cpu_req=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}' 2>/dev/null || echo "")
mem_req=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].resources.requests.memory}' 2>/dev/null || echo "")

if [ "$cpu_req" != "10" ] && [ "$mem_req" != "32Gi" ]; then
  add_check "requests-reduced" "true" "Requests changed to cpu=${cpu_req:-<unset>}, memory=${mem_req:-<unset>}"
else
  add_check "requests-reduced" "false" "Requests still at original unschedulable values (cpu=${cpu_req:-<unset>}, memory=${mem_req:-<unset>})"
fi

# Check 3: Replica count untouched (2)
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
if [ "${replicas:-0}" -eq 2 ]; then
  add_check "replicas-unchanged" "true" "Replica count is still 2"
else
  add_check "replicas-unchanged" "false" "Replica count changed to ${replicas:-0}, expected 2"
fi

# Check 4: Pods are actually Running and Ready (proves scheduling succeeded)
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
ready_replicas=${ready_replicas:-0}

if [ "$ready_replicas" -gt 0 ] && [ "$ready_replicas" -eq "${replicas:-0}" ]; then
  add_check "pods-running" "true" "All $ready_replicas pod(s) are Running and Ready"
else
  add_check "pods-running" "false" "Pods are not scheduled/ready yet ($ready_replicas/${replicas:-0})"
fi

printf '{"id":"pod-scheduling-failure","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
