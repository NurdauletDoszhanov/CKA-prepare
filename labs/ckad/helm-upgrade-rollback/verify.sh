#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="helm-lab"
RELEASE="webshop"
DEP="webshop"
CM="webshop-config"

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
  printf '{"id":"helm-upgrade-rollback","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
}

if ! kubectl --kubeconfig "$KUBECONFIG" get namespace "$NS" >/dev/null 2>&1; then
  add_check "namespace-exists" "false" "Namespace $NS not found"
  finish
fi
add_check "namespace-exists" "true" "Namespace $NS exists"

# Check: Helm release exists and is in a clean "deployed" state
release_status=$(helm --kubeconfig "$KUBECONFIG" status "$RELEASE" -n "$NS" -o json 2>/dev/null | jq -r '.info.status // ""' || echo "")
if [ "$release_status" = "deployed" ]; then
  add_check "helm-release-deployed" "true" "Helm release $RELEASE status is 'deployed'"
else
  add_check "helm-release-deployed" "false" "Helm release $RELEASE status is '${release_status:-<not found>}', expected 'deployed'"
fi

# Check: Deployment fully and cleanly rolled out (not just "enough old Pods
# happen to still be Ready" during a stuck rollout — updatedReplicas and
# total replicas must also match desired, with zero unavailable).
dep_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" -o json 2>/dev/null || echo '{}')
desired_replicas=$(echo "$dep_json" | jq -r '.spec.replicas // 0')
ready_replicas=$(echo "$dep_json" | jq -r '.status.readyReplicas // 0')
updated_replicas=$(echo "$dep_json" | jq -r '.status.updatedReplicas // 0')
total_replicas=$(echo "$dep_json" | jq -r '.status.replicas // 0')
unavailable_replicas=$(echo "$dep_json" | jq -r '.status.unavailableReplicas // 0')

if [ "${desired_replicas:-0}" != "0" ] \
  && [ "$ready_replicas" = "$desired_replicas" ] \
  && [ "$updated_replicas" = "$desired_replicas" ] \
  && [ "$total_replicas" = "$desired_replicas" ] \
  && [ "$unavailable_replicas" = "0" ]; then
  add_check "deployment-ready" "true" "Deployment $DEP is fully rolled out: ${ready_replicas}/${desired_replicas} Ready, all updated"
else
  add_check "deployment-ready" "false" "Deployment $DEP: ready=${ready_replicas}, updated=${updated_replicas}, total=${total_replicas}, unavailable=${unavailable_replicas}, desired=${desired_replicas}"
fi

# Check: image tag fixed (a real, pullable nginx tag, not the broken one)
image=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

case "$image" in
  nginx:*typo9999*)
    add_check "image-fixed" "false" "Container image is still the broken tag: $image"
    ;;
  nginx:*)
    add_check "image-fixed" "true" "Container image is $image"
    ;;
  *)
    add_check "image-fixed" "false" "Container image is '${image:-<unset>}', expected an nginx:<valid-tag> image"
    ;;
esac

# Check: ConfigMap message updated to the new required text (a blind rollback to
# revision 1 would restore the *old* message and fail this check — the release
# must be upgraded with the corrected values, not just rolled back).
message=$(kubectl --kubeconfig "$KUBECONFIG" get configmap "$CM" -n "$NS" \
  -o jsonpath='{.data.MESSAGE}' 2>/dev/null || echo "")

if [ "$message" = "Webshop is back online" ]; then
  add_check "configmap-message-updated" "true" "ConfigMap $CM MESSAGE is up to date"
else
  add_check "configmap-message-updated" "false" "ConfigMap $CM MESSAGE is '${message:-<unset>}', expected 'Webshop is back online'"
fi

finish
