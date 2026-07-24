#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="prod-workloads"
ROLE="oncall-viewer"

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

if kubectl --kubeconfig "$KUBECONFIG" get role "$ROLE" -n "$NS" >/dev/null 2>&1; then
  add_check "role-exists" "true" "Role $ROLE exists"
else
  add_check "role-exists" "false" "Role $ROLE not found"
  printf '{"id":"restrict-exec-via-rbac","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

exec_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i create pods/exec -n "$NS" \
  --as=oncall-user --as-group=oncall-team 2>/dev/null || echo "error")

if [ "$exec_check" = "no" ]; then
  add_check "exec-blocked" "true" "oncall-team can no longer create pods/exec"
else
  add_check "exec-blocked" "false" "oncall-team can-i create pods/exec returned: ${exec_check}"
fi

attach_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i create pods/attach -n "$NS" \
  --as=oncall-user --as-group=oncall-team 2>/dev/null || echo "error")

if [ "$attach_check" = "no" ]; then
  add_check "attach-blocked" "true" "oncall-team can no longer create pods/attach"
else
  add_check "attach-blocked" "false" "oncall-team can-i create pods/attach returned: ${attach_check}"
fi

get_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i get pods -n "$NS" \
  --as=oncall-user --as-group=oncall-team 2>/dev/null || echo "error")
list_check=$(kubectl --kubeconfig "$KUBECONFIG" auth can-i list pods -n "$NS" \
  --as=oncall-user --as-group=oncall-team 2>/dev/null || echo "error")

if [ "$get_check" = "yes" ] && [ "$list_check" = "yes" ]; then
  add_check "read-access-preserved" "true" "oncall-team still has get/list access on pods"
else
  add_check "read-access-preserved" "false" "oncall-team read access broken (get=${get_check}, list=${list_check})"
fi

printf '{"id":"restrict-exec-via-rbac","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
