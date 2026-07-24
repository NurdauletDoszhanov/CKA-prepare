#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="edge-proxy"
POD="proxy-worker"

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

if kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  add_check "pod-exists" "true" "Pod $POD exists"
else
  add_check "pod-exists" "false" "Pod $POD not found"
  printf '{"id":"restrict-syscalls-seccomp","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

pod_type=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.securityContext.seccompProfile.type}' 2>/dev/null || echo "")
container_type=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].securityContext.seccompProfile.type}' 2>/dev/null || echo "")

if [ "$pod_type" = "RuntimeDefault" ] || [ "$container_type" = "RuntimeDefault" ]; then
  add_check "seccomp-runtimedefault" "true" "seccompProfile.type is RuntimeDefault"
else
  add_check "seccomp-runtimedefault" "false" "seccompProfile.type is pod=${pod_type:-unset}, container=${container_type:-unset} (expected RuntimeDefault)"
fi

phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [ "$phase" = "Running" ]; then
  add_check "pod-running" "true" "Pod is Running"
else
  add_check "pod-running" "false" "Pod phase is ${phase:-unknown} (expected Running)"
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.containers[0].image}' 2>/dev/null || echo "")

if [ -n "$image" ]; then
  add_check "container-preserved" "true" "Container image ${image} preserved"
else
  add_check "container-preserved" "false" "Could not determine container image"
fi

printf '{"id":"restrict-syscalls-seccomp","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
