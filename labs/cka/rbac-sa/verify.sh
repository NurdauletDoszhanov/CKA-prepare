#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-lab"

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

if kubectl --kubeconfig "$KUBECONFIG" get sa deployer -n "$NS" >/dev/null 2>&1; then
  add_check "serviceaccount" "true" "ServiceAccount deployer exists"
else
  add_check "serviceaccount" "false" "ServiceAccount deployer not found"
fi

if kubectl --kubeconfig "$KUBECONFIG" get role pod-reader -n "$NS" >/dev/null 2>&1; then
  add_check "role-exists" "true" "Role pod-reader exists"
else
  add_check "role-exists" "false" "Role pod-reader not found"
  printf '{"id":"rbac-sa","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Verify role grants get/list/watch on pods
role_json=$(kubectl --kubeconfig "$KUBECONFIG" get role pod-reader -n "$NS" -o json 2>/dev/null || echo "{}")
has_pods=$(printf '%s' "$role_json" | jq -r '
  [.rules[]?
    | select((.resources // []) | index("pods") or index("*"))
    | .verbs // []
  ] | flatten | unique | @csv
' 2>/dev/null || echo "")

verbs_ok=true
for v in get list watch; do
  echo "$has_pods" | grep -qi "$v" || verbs_ok=false
done

if [ "$verbs_ok" = "true" ]; then
  add_check "role-verbs" "true" "Role allows get,list,watch on pods"
else
  add_check "role-verbs" "false" "Role missing required verbs on pods"
fi

if kubectl --kubeconfig "$KUBECONFIG" get rolebinding deployer-pod-reader -n "$NS" >/dev/null 2>&1; then
  add_check "rolebinding-exists" "true" "RoleBinding deployer-pod-reader exists"
else
  add_check "rolebinding-exists" "false" "RoleBinding deployer-pod-reader not found"
  printf '{"id":"rbac-sa","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

rb_role=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deployer-pod-reader -n "$NS" \
  -o jsonpath='{.roleRef.name}' 2>/dev/null || echo "")
rb_kind=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deployer-pod-reader -n "$NS" \
  -o jsonpath='{.roleRef.kind}' 2>/dev/null || echo "")
rb_sa=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deployer-pod-reader -n "$NS" \
  -o jsonpath='{.subjects[0].name}' 2>/dev/null || echo "")
rb_sa_ns=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deployer-pod-reader -n "$NS" \
  -o jsonpath='{.subjects[0].namespace}' 2>/dev/null || echo "")

if [ "$rb_role" = "pod-reader" ] && [ "$rb_kind" = "Role" ] \
  && [ "$rb_sa" = "deployer" ] && { [ -z "$rb_sa_ns" ] || [ "$rb_sa_ns" = "$NS" ]; }; then
  add_check "binding-correct" "true" "RoleBinding links deployer SA to pod-reader Role"
else
  add_check "binding-correct" "false" "RoleBinding subjects/roleRef are incorrect"
fi

printf '{"id":"rbac-sa","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
