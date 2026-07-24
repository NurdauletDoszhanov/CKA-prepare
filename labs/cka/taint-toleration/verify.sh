#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="hr-app"
DEPLOY="backend-app"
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
  printf '{"id":"taint-toleration","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Taint tier=backend:NoSchedule is still on the node
node_taint=$(kubectl --kubeconfig "$KUBECONFIG" get node "$NODE" -o jsonpath='{.spec.taints[?(@.key=="tier")].effect}' 2>/dev/null || echo "")
node_value=$(kubectl --kubeconfig "$KUBECONFIG" get node "$NODE" -o jsonpath='{.spec.taints[?(@.key=="tier")].value}' 2>/dev/null || echo "")

if [ "$node_taint" = "NoSchedule" ] && [ "$node_value" = "backend" ]; then
  add_check "node-tainted" "true" "Node $NODE remains tainted with tier=backend:NoSchedule"
else
  add_check "node-tainted" "false" "Taint tier=backend:NoSchedule not found on node $NODE"
fi

# Check 3: Deployment has the toleration
tolerations_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.template.spec.tolerations}' 2>/dev/null || echo "[]")
has_toleration=$(echo "$tolerations_json" | jq -r '.[]? | select(.key=="tier" and .value=="backend" and .effect=="NoSchedule") | .key' 2>/dev/null || echo "")

if [ -n "$has_toleration" ]; then
  add_check "toleration-configured" "true" "Deployment configured with correct toleration for tier=backend:NoSchedule"
else
  add_check "toleration-configured" "false" "Correct toleration for tier=backend:NoSchedule not found in Deployment spec"
fi

# Check 4: Pods are Running (which means scheduling worked)
if [ "$has_toleration" = "tier" ]; then
  ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  desired_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
  ready_replicas=${ready_replicas:-0}
  desired_replicas=${desired_replicas:-0}

  if [ "$ready_replicas" -gt 0 ] && [ "$ready_replicas" -eq "$desired_replicas" ]; then
    add_check "pods-running" "true" "All $ready_replicas pods are scheduled and running successfully"
  else
    add_check "pods-running" "false" "Pods are not scheduled or not ready yet ($ready_replicas/$desired_replicas ready)"
  fi
else
  add_check "pods-running" "false" "Cannot verify running pods because toleration is missing"
fi

printf '{"id":"taint-toleration","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
