#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="secure-app"
NP="backend-allow-frontend"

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

if kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" >/dev/null 2>&1; then
  add_check "policy-exists" "true" "NetworkPolicy $NP exists"
else
  add_check "policy-exists" "false" "NetworkPolicy $NP not found in $NS"
  printf '{"id":"network-policy","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

pod_selector=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" \
  -o jsonpath='{.spec.podSelector.matchLabels.app}' 2>/dev/null || echo "")

if [ "$pod_selector" = "backend" ]; then
  add_check "pod-selector" "true" "podSelector targets app=backend"
else
  add_check "pod-selector" "false" "podSelector app=${pod_selector:-<missing>}, expected backend"
fi

from_app=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" \
  -o jsonpath='{.spec.ingress[0].from[0].podSelector.matchLabels.app}' 2>/dev/null || echo "")

if [ "$from_app" = "frontend" ]; then
  add_check "from-frontend" "true" "Ingress allows pods labeled app=frontend"
else
  add_check "from-frontend" "false" "from podSelector app=${from_app:-<missing>}, expected frontend"
fi

port=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" \
  -o jsonpath='{.spec.ingress[0].ports[0].port}' 2>/dev/null || echo "")
proto=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" \
  -o jsonpath='{.spec.ingress[0].ports[0].protocol}' 2>/dev/null || echo "TCP")

if [ "$port" = "80" ] && { [ -z "$proto" ] || [ "$proto" = "TCP" ]; }; then
  add_check "port-80" "true" "Ingress allows TCP port 80"
else
  add_check "port-80" "false" "port=${port:-<missing>} protocol=${proto:-TCP}, expected TCP/80"
fi

# Check 5 — frontend can reach backend when policy allows it
if kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/frontend -n "$NS" --timeout=30s >/dev/null 2>&1 \
  && kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/backend -n "$NS" --timeout=30s >/dev/null 2>&1; then
  if kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" deploy/frontend -- \
    wget -qO- --timeout=5 http://backend-svc/ >/dev/null 2>&1; then
    add_check "connectivity" "true" "frontend pod can reach backend-svc on port 80"
  else
    add_check "connectivity" "false" "frontend cannot reach backend-svc:80 (check NetworkPolicy rules)"
  fi
else
  add_check "connectivity" "false" "frontend/backend Deployments are not ready for connectivity test"
fi

printf '{"id":"network-policy","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
