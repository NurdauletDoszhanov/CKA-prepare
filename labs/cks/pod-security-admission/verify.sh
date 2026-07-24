#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="secure-checkout"
POD="checkout-worker"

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

enforce_label=$(kubectl --kubeconfig "$KUBECONFIG" get namespace "$NS" \
  -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}' 2>/dev/null || echo "")
if [ "$enforce_label" != "restricted" ]; then
  add_check "namespace-enforce-label" "false" "Namespace ${NS} enforce label is ${enforce_label:-missing} (expected restricted)"
  printf '{"id":"pod-security-admission","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi
add_check "namespace-enforce-label" "true" "Namespace ${NS} still enforces restricted PSS"

if kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  add_check "pod-exists" "true" "Pod $POD exists (was admitted under restricted)"
else
  add_check "pod-exists" "false" "Pod $POD not found (fix not applied / rejected again)"
  printf '{"id":"pod-security-admission","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

pod_json=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null || echo "{}")
run_as_non_root=$(printf '%s' "$pod_json" | jq -r '.spec.securityContext.runAsNonRoot // .spec.containers[0].securityContext.runAsNonRoot // "null"')
drop_all=$(printf '%s' "$pod_json" | jq -r '[.spec.containers[0].securityContext.capabilities.drop[]? ] | index("ALL") != null')
allow_priv_esc=$(printf '%s' "$pod_json" | jq -r '.spec.containers[0].securityContext.allowPrivilegeEscalation')

if [ "$run_as_non_root" = "true" ] && [ "$drop_all" = "true" ] && [ "$allow_priv_esc" = "false" ]; then
  add_check "securitycontext-hardened" "true" "runAsNonRoot=true, capabilities drop ALL, allowPrivilegeEscalation=false"
else
  add_check "securitycontext-hardened" "false" "runAsNonRoot=${run_as_non_root}, dropAll=${drop_all}, allowPrivilegeEscalation=${allow_priv_esc}"
fi

phase=$(printf '%s' "$pod_json" | jq -r '.status.phase')
if [ "$phase" = "Running" ]; then
  add_check "pod-running" "true" "Pod is Running (proves admission under restricted succeeded)"
else
  add_check "pod-running" "false" "Pod phase is ${phase} (expected Running)"
fi

printf '{"id":"pod-security-admission","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
