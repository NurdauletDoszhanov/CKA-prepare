#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="rbac-lab"
SA="system:serviceaccount:rbac-lab:deploy-bot"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  detail=$(printf '%s' "$detail" | sed 's/\\/\\\\/g; s/"/\\"/g')
  checks=$(printf '%s' "$checks" | sed "s/]$//")
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

finish() {
  printf '{"id":"rbac-role-least-privilege","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
}

# can-i returns "yes"/"no" on stdout; exit code is non-zero for "no", so never let it trip set -e.
can_i() {
  kubectl --kubeconfig "$KUBECONFIG" auth can-i "$@" --as="$SA" 2>/dev/null || true
}

if ! kubectl --kubeconfig "$KUBECONFIG" get namespace "$NS" >/dev/null 2>&1; then
  add_check "namespace-exists" "false" "Namespace $NS not found"
  finish
fi
add_check "namespace-exists" "true" "Namespace $NS exists"

if kubectl --kubeconfig "$KUBECONFIG" get serviceaccount deploy-bot -n "$NS" >/dev/null 2>&1; then
  add_check "serviceaccount-exists" "true" "ServiceAccount deploy-bot exists in $NS"
else
  add_check "serviceaccount-exists" "false" "ServiceAccount deploy-bot not found in $NS"
  finish
fi

# Check: RoleBinding subject fixed to deploy-bot
rb_subject=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deploy-bot-binding -n "$NS" \
  -o jsonpath='{.subjects[0].name}' 2>/dev/null || echo "")
rb_subject_kind=$(kubectl --kubeconfig "$KUBECONFIG" get rolebinding deploy-bot-binding -n "$NS" \
  -o jsonpath='{.subjects[0].kind}' 2>/dev/null || echo "")

if [ "$rb_subject" = "deploy-bot" ] && [ "$rb_subject_kind" = "ServiceAccount" ]; then
  add_check "rolebinding-subject-fixed" "true" "RoleBinding deploy-bot-binding subject is ServiceAccount deploy-bot"
else
  add_check "rolebinding-subject-fixed" "false" "RoleBinding subject is kind=${rb_subject_kind:-<none>} name=${rb_subject:-<none>}, expected ServiceAccount deploy-bot"
fi

# Check: stray cluster-admin ClusterRoleBinding removed
if kubectl --kubeconfig "$KUBECONFIG" get clusterrolebinding legacy-full-access >/dev/null 2>&1; then
  add_check "clusterrolebinding-removed" "false" "ClusterRoleBinding legacy-full-access still exists"
else
  add_check "clusterrolebinding-removed" "true" "ClusterRoleBinding legacy-full-access has been removed"
fi

# Check: pods read access (get, list, watch)
pods_get=$(can_i get pods -n "$NS")
pods_list=$(can_i list pods -n "$NS")
pods_watch=$(can_i watch pods -n "$NS")
if [ "$pods_get" = "yes" ] && [ "$pods_list" = "yes" ] && [ "$pods_watch" = "yes" ]; then
  add_check "pods-read-access" "true" "deploy-bot can get/list/watch pods in $NS"
else
  add_check "pods-read-access" "false" "get=${pods_get}, list=${pods_list}, watch=${pods_watch} (all must be yes)"
fi

# Check: deployments + replicasets read access (get, list, watch)
dep_get=$(can_i get deployments -n "$NS")
dep_list=$(can_i list deployments -n "$NS")
dep_watch=$(can_i watch deployments -n "$NS")
rs_get=$(can_i get replicasets -n "$NS")
rs_list=$(can_i list replicasets -n "$NS")
rs_watch=$(can_i watch replicasets -n "$NS")
if [ "$dep_get" = "yes" ] && [ "$dep_list" = "yes" ] && [ "$dep_watch" = "yes" ] \
  && [ "$rs_get" = "yes" ] && [ "$rs_list" = "yes" ] && [ "$rs_watch" = "yes" ]; then
  add_check "workloads-read-access" "true" "deploy-bot can get/list/watch deployments and replicasets in $NS"
else
  add_check "workloads-read-access" "false" "deployments(get=${dep_get},list=${dep_list},watch=${dep_watch}) replicasets(get=${rs_get},list=${rs_list},watch=${rs_watch})"
fi

# Check: configmaps read access (get, list)
cm_get=$(can_i get configmaps -n "$NS")
cm_list=$(can_i list configmaps -n "$NS")
if [ "$cm_get" = "yes" ] && [ "$cm_list" = "yes" ]; then
  add_check "configmaps-read-access" "true" "deploy-bot can get/list configmaps in $NS"
else
  add_check "configmaps-read-access" "false" "get=${cm_get}, list=${cm_list} (both must be yes)"
fi

# Check: no write verbs anywhere in the namespace
del_pods=$(can_i delete pods -n "$NS")
create_dep=$(can_i create deployments -n "$NS")
patch_cm=$(can_i patch configmaps -n "$NS")
if [ "$del_pods" = "no" ] && [ "$create_dep" = "no" ] && [ "$patch_cm" = "no" ]; then
  add_check "no-write-verbs" "true" "deploy-bot has no delete/create/patch access on pods/deployments/configmaps"
else
  add_check "no-write-verbs" "false" "delete-pods=${del_pods}, create-deployments=${create_dep}, patch-configmaps=${patch_cm} (all must be no)"
fi

# Check: no cluster-scoped or cross-namespace access (proves cluster-admin is really gone)
all_ns_pods=$(can_i get pods --all-namespaces)
create_ns=$(can_i create namespaces)
if [ "$all_ns_pods" = "no" ] && [ "$create_ns" = "no" ]; then
  add_check "no-cluster-scoped-access" "true" "deploy-bot has no cross-namespace or cluster-scoped access"
else
  add_check "no-cluster-scoped-access" "false" "get-pods-all-namespaces=${all_ns_pods}, create-namespaces=${create_ns} (both must be no)"
fi

finish
