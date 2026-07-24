#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="cordon-lab"
DEPLOY="steady-app"
NODE="k3d-exam-server-0"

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
  printf '{"id":"node-cordon-maintenance","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Node is marked unschedulable
unschedulable=$(kubectl --kubeconfig "$KUBECONFIG" get node "$NODE" -o jsonpath='{.spec.unschedulable}' 2>/dev/null || echo "")

if [ "$unschedulable" = "true" ]; then
  add_check "node-cordoned" "true" "Node $NODE is marked unschedulable"
else
  add_check "node-cordoned" "false" "Node $NODE is not marked unschedulable"
fi

# Check 3: Node was not deleted/replaced (still Ready condition present)
node_ready=$(kubectl --kubeconfig "$KUBECONFIG" get node "$NODE" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")

if [ "$node_ready" = "True" ]; then
  add_check "node-still-ready" "true" "Node $NODE is still Ready (not removed)"
else
  add_check "node-still-ready" "false" "Node $NODE is not Ready or missing"
fi

# Check 4: Existing steady-app pods are still Running (not evicted/drained)
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
desired_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready_replicas=${ready_replicas:-0}
desired_replicas=${desired_replicas:-0}

if [ "$ready_replicas" -gt 0 ] && [ "$ready_replicas" -eq "$desired_replicas" ]; then
  add_check "pods-still-running" "true" "All $ready_replicas pod(s) are still Running and Ready"
else
  add_check "pods-still-running" "false" "Pods are not all Running/Ready ($ready_replicas/$desired_replicas) — they may have been evicted"
fi

printf '{"id":"node-cordon-maintenance","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
