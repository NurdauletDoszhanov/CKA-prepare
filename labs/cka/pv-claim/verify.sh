#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="storage"
PVC="mysql-pvc"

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

# Check 1: PVC exists
if kubectl --kubeconfig "$KUBECONFIG" get pvc "$PVC" -n "$NS" >/dev/null 2>&1; then
  add_check "pvc-exists" "true" "PersistentVolumeClaim $PVC exists in namespace $NS"
else
  add_check "pvc-exists" "false" "PersistentVolumeClaim $PVC not found in namespace $NS"
  printf '{"id":"pv-claim","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: PVC is Bound
status=$(kubectl --kubeconfig "$KUBECONFIG" get pvc "$PVC" -n "$NS" \
  -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [ "$status" = "Bound" ]; then
  add_check "pvc-bound" "true" "PersistentVolumeClaim status is Bound"
else
  add_check "pvc-bound" "false" "PersistentVolumeClaim status is ${status:-Pending}"
fi

# Check 3: PVC request size <= 2Gi
request_storage=$(kubectl --kubeconfig "$KUBECONFIG" get pvc "$PVC" -n "$NS" \
  -o jsonpath='{.spec.resources.requests.storage}' 2>/dev/null || echo "")

# Extract size number (e.g. "2Gi" -> "2")
size_num=$(echo "$request_storage" | sed 's/[^0-9]//g' || echo 0)

if [ -n "$size_num" ] && [ "$size_num" -le 2 ]; then
  add_check "pvc-size-correct" "true" "PVC request storage is ${request_storage} (<= 2Gi)"
else
  add_check "pvc-size-correct" "false" "PVC requests ${request_storage}, expected <= 2Gi"
fi

printf '{"id":"pv-claim","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
