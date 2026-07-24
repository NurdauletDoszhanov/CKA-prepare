#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="legacy-app"
DEPLOY="legacy-web"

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

if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found"
  printf '{"id":"enforce-readonly-and-nonroot-runtime","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

dep_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null || echo "{}")

run_as_non_root=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].securityContext.runAsNonRoot // false')
run_as_user=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].securityContext.runAsUser // 0')

if [ "$run_as_non_root" = "true" ] && [ "$run_as_user" != "0" ] && [ "$run_as_user" != "null" ]; then
  add_check "nonroot-user" "true" "runAsNonRoot=true, runAsUser=${run_as_user}"
else
  add_check "nonroot-user" "false" "runAsNonRoot=${run_as_non_root}, runAsUser=${run_as_user}"
fi

readonly_fs=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem // false')

if [ "$readonly_fs" = "true" ]; then
  add_check "readonly-rootfs" "true" "readOnlyRootFilesystem is true"
else
  add_check "readonly-rootfs" "false" "readOnlyRootFilesystem is ${readonly_fs} (expected true)"
fi

drop_all=$(printf '%s' "$dep_json" | jq -r '[.spec.template.spec.containers[0].securityContext.capabilities.drop[]? ] | index("ALL") != null')

if [ "$drop_all" = "true" ]; then
  add_check "capabilities-dropped" "true" "capabilities.drop includes ALL"
else
  add_check "capabilities-dropped" "false" "capabilities.drop does not include ALL"
fi

net_bind=$(printf '%s' "$dep_json" | jq -r '[.spec.template.spec.containers[0].securityContext.capabilities.add[]? ] | index("NET_BIND_SERVICE") != null')

if [ "$net_bind" = "true" ]; then
  add_check "net-bind-service-added" "true" "capabilities.add includes NET_BIND_SERVICE (needed to bind port 80 as non-root)"
else
  add_check "net-bind-service-added" "false" "capabilities.add does not include NET_BIND_SERVICE; nginx cannot bind port 80 as non-root without it"
fi

req_cpu=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].resources.requests.cpu // ""')
req_mem=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].resources.requests.memory // ""')
lim_cpu=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].resources.limits.cpu // ""')
lim_mem=$(printf '%s' "$dep_json" | jq -r '.spec.template.spec.containers[0].resources.limits.memory // ""')

if [ -n "$req_cpu" ] && [ -n "$req_mem" ] && [ -n "$lim_cpu" ] && [ -n "$lim_mem" ]; then
  add_check "resources-set" "true" "requests=${req_cpu}/${req_mem}, limits=${lim_cpu}/${lim_mem}"
else
  add_check "resources-set" "false" "Missing requests/limits (requests=${req_cpu:-none}/${req_mem:-none}, limits=${lim_cpu:-none}/${lim_mem:-none})"
fi

if kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/"$DEPLOY" -n "$NS" --timeout=90s >/dev/null 2>&1; then
  ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  if [ "${ready:-0}" -ge 1 ]; then
    add_check "pod-running-ready" "true" "Deployment has ${ready} ready replica(s) with hardened settings applied"
  else
    add_check "pod-running-ready" "false" "Deployment has no ready replicas"
  fi
else
  add_check "pod-running-ready" "false" "Deployment rollout did not become ready within timeout (emptyDir mounts likely missing/incorrect)"
fi

printf '{"id":"enforce-readonly-and-nonroot-runtime","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
