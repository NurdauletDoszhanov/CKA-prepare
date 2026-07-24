#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="team-quota"
DEPLOY="api"
QUOTA="team-quota"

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
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists in $NS"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"resource-quota-namespace","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: ResourceQuota untouched
quota_cpu=$(kubectl --kubeconfig "$KUBECONFIG" get resourcequota "$QUOTA" -n "$NS" \
  -o jsonpath='{.spec.hard.limits\.cpu}' 2>/dev/null || echo "")
quota_mem=$(kubectl --kubeconfig "$KUBECONFIG" get resourcequota "$QUOTA" -n "$NS" \
  -o jsonpath='{.spec.hard.limits\.memory}' 2>/dev/null || echo "")

if [ "$quota_cpu" = "1" ] && [ "$quota_mem" = "512Mi" ]; then
  add_check "quota-untouched" "true" "ResourceQuota team-quota still caps limits.cpu=1, limits.memory=512Mi"
else
  add_check "quota-untouched" "false" "ResourceQuota shows limits.cpu=${quota_cpu:-<unset>}, limits.memory=${quota_mem:-<unset>}, expected 1 / 512Mi"
fi

# Check 3: all desired replicas are Ready (proves the fit works in practice)
replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

if [ "${replicas:-0}" -ge 1 ] 2>/dev/null && [ "${ready:-0}" = "${replicas:-0}" ]; then
  add_check "all-replicas-ready" "true" "All $replicas desired replicas are Ready"
else
  add_check "all-replicas-ready" "false" "readyReplicas=${ready:-0} of desired replicas=${replicas:-0}"
fi

# Check 4: total requested limits (replicas x per-pod limits) fit within the quota
cpu_limit_mi=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.template.spec.containers[0].resources.limits.cpu // "0"' 2>/dev/null || echo "0")
mem_limit=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.template.spec.containers[0].resources.limits.memory // "0Mi"' 2>/dev/null || echo "0Mi")

# Convert cpu (e.g. "300m" or "1") to millicores
if [[ "$cpu_limit_mi" == *m ]]; then
  cpu_millicores=${cpu_limit_mi%m}
else
  cpu_millicores=$(( ${cpu_limit_mi:-0} * 1000 ))
fi
# Convert memory (e.g. "256Mi") to Mi
if [[ "$mem_limit" == *Mi ]]; then
  mem_mi=${mem_limit%Mi}
elif [[ "$mem_limit" == *Gi ]]; then
  mem_mi=$(( ${mem_limit%Gi} * 1024 ))
else
  mem_mi=0
fi

total_cpu=$(( cpu_millicores * ${replicas:-0} ))
total_mem=$(( mem_mi * ${replicas:-0} ))

if [ "$total_cpu" -le 1000 ] && [ "$total_mem" -le 512 ]; then
  add_check "fits-within-quota" "true" "Total requested: ${total_cpu}m CPU / ${total_mem}Mi memory, within 1000m / 512Mi quota"
else
  add_check "fits-within-quota" "false" "Total requested: ${total_cpu}m CPU / ${total_mem}Mi memory exceeds the 1000m / 512Mi quota"
fi

printf '{"id":"resource-quota-namespace","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
