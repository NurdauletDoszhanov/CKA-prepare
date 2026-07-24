#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="cm-crashloop"
DEPLOY="config-app"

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
  printf '{"id":"crashloop-configmap","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: The env var's configMapKeyRef points at a key that actually exists
env_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].env}' 2>/dev/null || echo "[]")
cm_name=$(printf '%s' "$env_json" | jq -r '.[]? | select(.valueFrom.configMapKeyRef) | .valueFrom.configMapKeyRef.name' 2>/dev/null | head -n1)
cm_key=$(printf '%s' "$env_json" | jq -r '.[]? | select(.valueFrom.configMapKeyRef) | .valueFrom.configMapKeyRef.key' 2>/dev/null | head -n1)

if [ -n "${cm_name:-}" ] && [ -n "${cm_key:-}" ] && kubectl --kubeconfig "$KUBECONFIG" get configmap "$cm_name" -n "$NS" >/dev/null 2>&1; then
  cm_has_key=$(kubectl --kubeconfig "$KUBECONFIG" get configmap "$cm_name" -n "$NS" -o json 2>/dev/null | jq -r --arg k "$cm_key" '.data // {} | has($k)')
else
  cm_has_key="false"
fi

if [ "$cm_has_key" = "true" ]; then
  add_check "configmap-key-resolves" "true" "configMapKeyRef ${cm_name:-<none>}/${cm_key:-<none>} resolves to an existing key"
else
  add_check "configmap-key-resolves" "false" "configMapKeyRef ${cm_name:-<none>}/${cm_key:-<none>} does not resolve to an existing key"
fi

# Check 3: Pods are Running and Ready (proves the container config error is gone)
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
desired_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready_replicas=${ready_replicas:-0}
desired_replicas=${desired_replicas:-0}

if [ "$ready_replicas" -gt 0 ] && [ "$ready_replicas" -eq "$desired_replicas" ]; then
  add_check "pods-running" "true" "All $ready_replicas pod(s) are Running and Ready"
else
  add_check "pods-running" "false" "Pods are not Ready yet ($ready_replicas/$desired_replicas)"
fi

# Check 4: No container is currently waiting on CreateContainerConfigError
bad_waiting=$(kubectl --kubeconfig "$KUBECONFIG" get pods -n "$NS" -l app=config-app -o json 2>/dev/null \
  | jq -r '[.items[]?.status.containerStatuses[]?.state.waiting.reason // empty] | map(select(. == "CreateContainerConfigError")) | length' 2>/dev/null || echo "0")
bad_waiting=${bad_waiting:-0}

if [ "$bad_waiting" -eq 0 ]; then
  add_check "no-config-error" "true" "No container is stuck in CreateContainerConfigError"
else
  add_check "no-config-error" "false" "$bad_waiting container(s) still stuck in CreateContainerConfigError"
fi

printf '{"id":"crashloop-configmap","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
