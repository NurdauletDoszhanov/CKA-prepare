#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sa-lab"
POD="app-runner-pod"
SA="app-runner"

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
  printf '{"id":"serviceaccount-token","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: ServiceAccount app-runner exists
if kubectl --kubeconfig "$KUBECONFIG" get serviceaccount "$SA" -n "$NS" >/dev/null 2>&1; then
  add_check "serviceaccount-exists" "true" "ServiceAccount $SA exists in $NS"
else
  add_check "serviceaccount-exists" "false" "ServiceAccount $SA not found in $NS"
fi

# Check 3: Pod uses the custom ServiceAccount
pod_sa=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.serviceAccountName}' 2>/dev/null || echo "")

if [ "$pod_sa" = "$SA" ]; then
  add_check "pod-uses-custom-sa" "true" "Pod uses ServiceAccount $SA"
else
  add_check "pod-uses-custom-sa" "false" "Pod serviceAccountName=${pod_sa:-<unset>}, expected $SA"
fi

# Check 4: automount disabled and no kube-api-access token volume mounted
automount=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" \
  -o jsonpath='{.spec.automountServiceAccountToken}' 2>/dev/null || echo "")
token_mount=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.spec.containers[0].volumeMounts[]?.name] | map(select(startswith("kube-api-access"))) | length' 2>/dev/null || echo "1")

if [ "$automount" = "false" ] && [ "${token_mount:-1}" = "0" ]; then
  add_check "automount-disabled" "true" "automountServiceAccountToken is false and no token volume is mounted"
else
  add_check "automount-disabled" "false" "automountServiceAccountToken=${automount:-<unset>}, token volume mounts found=${token_mount:-<unknown>}"
fi

printf '{"id":"serviceaccount-token","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
