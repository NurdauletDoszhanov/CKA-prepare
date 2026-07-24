#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ingress-demo"
ING="site-ingress"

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

# Check 1: Ingress exists
if kubectl --kubeconfig "$KUBECONFIG" get ingress "$ING" -n "$NS" >/dev/null 2>&1; then
  add_check "ingress-exists" "true" "Ingress $ING exists in $NS"
else
  add_check "ingress-exists" "false" "Ingress $ING not found in $NS"
  printf '{"id":"ingress-path-routing","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

ing_json=$(kubectl --kubeconfig "$KUBECONFIG" get ingress "$ING" -n "$NS" -o json 2>/dev/null || echo "{}")

# Check 2: /blue path routes to blue-svc
blue_backend=$(printf '%s' "$ing_json" | jq -r '
  [.spec.rules[]?.http.paths[]? | select(.path == "/blue") | .backend.service.name] | first // ""
')

if [ "$blue_backend" = "blue-svc" ]; then
  add_check "blue-path-correct" "true" "/blue routes to blue-svc"
else
  add_check "blue-path-correct" "false" "/blue routes to '${blue_backend:-<none>}', expected blue-svc"
fi

# Check 3: /green path routes to green-svc
green_backend=$(printf '%s' "$ing_json" | jq -r '
  [.spec.rules[]?.http.paths[]? | select(.path == "/green") | .backend.service.name] | first // ""
')

if [ "$green_backend" = "green-svc" ]; then
  add_check "green-path-correct" "true" "/green routes to green-svc"
else
  add_check "green-path-correct" "false" "/green routes to '${green_backend:-<none>}', expected green-svc"
fi

# Check 4: Both backing Services still have Ready endpoints (sanity check on the apps themselves)
blue_ep=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints blue-svc -n "$NS" -o jsonpath='{.subsets[0].addresses[*].ip}' 2>/dev/null || echo "")
green_ep=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints green-svc -n "$NS" -o jsonpath='{.subsets[0].addresses[*].ip}' 2>/dev/null || echo "")

if [ -n "$blue_ep" ] && [ -n "$green_ep" ]; then
  add_check "backends-healthy" "true" "Both blue-svc and green-svc have healthy endpoints"
else
  add_check "backends-healthy" "false" "blue-svc or green-svc has no endpoints (blue='${blue_ep:-none}', green='${green_ep:-none}')"
fi

printf '{"id":"ingress-path-routing","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
