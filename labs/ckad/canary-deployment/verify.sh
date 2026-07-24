#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="canary-lab"
STABLE="web-stable"
CANARY="web-canary"
SVC="web-svc"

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

# Check 1: both Deployments exist
if kubectl --kubeconfig "$KUBECONFIG" get deployment "$CANARY" -n "$NS" >/dev/null 2>&1 \
  && kubectl --kubeconfig "$KUBECONFIG" get deployment "$STABLE" -n "$NS" >/dev/null 2>&1; then
  add_check "deployments-exist" "true" "Both $STABLE and $CANARY exist"
else
  add_check "deployments-exist" "false" "One or both of $STABLE / $CANARY are missing in $NS"
  printf '{"id":"canary-deployment","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: canary has fewer replicas than stable (a minority)
canary_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$CANARY" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
stable_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$STABLE" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")

if [ "${canary_replicas:-0}" -ge 1 ] 2>/dev/null && [ "${canary_replicas:-0}" -lt "${stable_replicas:-0}" ] 2>/dev/null; then
  add_check "canary-minority" "true" "canary replicas ($canary_replicas) < stable replicas ($stable_replicas)"
else
  add_check "canary-minority" "false" "canary replicas=${canary_replicas:-0}, stable replicas=${stable_replicas:-0}; expected canary to be a smaller positive minority"
fi

# Check 3: Service selector still only targets app=web (not track-specific)
selector_json=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" -o jsonpath='{.spec.selector}' 2>/dev/null || echo "{}")
selector_track=$(echo "$selector_json" | jq -r 'has("track")' 2>/dev/null || echo "true")
selector_app=$(echo "$selector_json" | jq -r '.app // empty' 2>/dev/null || echo "")

if [ "$selector_app" = "web" ] && [ "$selector_track" = "false" ]; then
  add_check "service-selector-shared" "true" "Service $SVC selector is app=web only (fronts both tracks)"
else
  add_check "service-selector-shared" "false" "Service $SVC selector is ${selector_json}, expected only {app: web}"
fi

# Check 4: Service endpoints include Pods from both Deployments
canary_pod_matches=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints "$SVC" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.subsets[]?.addresses[]?.targetRef.name] | map(select(startswith("web-canary"))) | length' 2>/dev/null || echo "0")
stable_pod_matches=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints "$SVC" -n "$NS" -o json 2>/dev/null \
  | jq -r '[.subsets[]?.addresses[]?.targetRef.name] | map(select(startswith("web-stable"))) | length' 2>/dev/null || echo "0")

if [ "${canary_pod_matches:-0}" -ge 1 ] 2>/dev/null && [ "${stable_pod_matches:-0}" -ge 1 ] 2>/dev/null; then
  add_check "endpoints-both-tracks" "true" "Endpoints include $stable_pod_matches stable and $canary_pod_matches canary pod(s)"
else
  add_check "endpoints-both-tracks" "false" "Endpoints have $stable_pod_matches stable and $canary_pod_matches canary pod(s); expected at least 1 of each"
fi

printf '{"id":"canary-deployment","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
