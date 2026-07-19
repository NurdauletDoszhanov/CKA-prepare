#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="quota-check"
DEPLOY="mem-stress"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  checks=$(printf '%s' "$checks" | sed "s/]$//" )
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

# Check 1: Deployment exists
if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists in namespace $NS"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in namespace $NS"
  printf '{"id":"pod-resources","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Memory limit is 150Mi
mem_limit=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "")

if [ "$mem_limit" = "150Mi" ]; then
  add_check "limit-correct" "true" "Memory limit is set to 150Mi"
else
  add_check "limit-correct" "false" "Memory limit is ${mem_limit:-<not-set>}, expected 150Mi"
fi

# Check 3: Pods are running stably (no restarts in the active replica)
pods_status=$(kubectl --kubeconfig "$KUBECONFIG" get pods -n "$NS" -l app=mem-stress \
  -o json 2>/dev/null || echo "")

if [ -n "$pods_status" ]; then
  running_count=$(echo "$pods_status" | jq '.items | map(select(.status.phase=="Running" and .status.containerStatuses[0].ready==true and .status.containerStatuses[0].restartCount==0)) | length' 2>/dev/null || echo 0)
  total_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo 0)
  running_count=${running_count:-0}
  total_replicas=${total_replicas:-0}
  
  if [ "$running_count" -ge "$total_replicas" ] && [ "$total_replicas" -gt 0 ]; then
    add_check "pods-healthy" "true" "Pods are healthy and running with zero restarts"
  else
    add_check "pods-healthy" "false" "Pods are crashing or not ready yet"
  fi
else
  add_check "pods-healthy" "false" "No pods found for deployment"
fi

printf '{"id":"pod-resources","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
