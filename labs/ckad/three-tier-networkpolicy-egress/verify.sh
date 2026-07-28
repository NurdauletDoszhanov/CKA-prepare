#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="shop"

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

if kubectl --kubeconfig "$KUBECONFIG" get networkpolicy backend-allow-frontend -n "$NS" >/dev/null 2>&1 \
   && kubectl --kubeconfig "$KUBECONFIG" get networkpolicy db-allow-backend-only -n "$NS" >/dev/null 2>&1; then
  add_check "both-policies-exist" "true" "Both backend-allow-frontend and db-allow-backend-only exist in $NS"
else
  add_check "both-policies-exist" "false" "One or both NetworkPolicies are missing in $NS"
  printf '{"id":"three-tier-networkpolicy-egress","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

backend_np=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy backend-allow-frontend -n "$NS" -o json 2>/dev/null || echo '{}')
db_np=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy db-allow-backend-only -n "$NS" -o json 2>/dev/null || echo '{}')

# Check: backend-allow-frontend targets tier:backend and has both policyTypes
backend_selector_ok=$(echo "$backend_np" | jq -r '
  (.spec.podSelector.matchLabels.tier == "backend") and
  ([.spec.policyTypes[]?] | index("Ingress") != null) and
  ([.spec.policyTypes[]?] | index("Egress") != null)
' 2>/dev/null || echo "false")

if [ "$backend_selector_ok" = "true" ]; then
  add_check "backend-np-selector-types" "true" "backend-allow-frontend selects tier:backend with policyTypes [Ingress, Egress]"
else
  add_check "backend-np-selector-types" "false" "backend-allow-frontend podSelector/policyTypes are wrong: $(echo "$backend_np" | jq -c '{podSelector, policyTypes: .spec.policyTypes}' 2>/dev/null)"
fi

# Check: backend-allow-frontend ingress allows tier:frontend on TCP 8080
backend_ingress_ok=$(echo "$backend_np" | jq -r '
  [.spec.ingress[]? | select(
    ([.from[]?.podSelector.matchLabels.tier] | index("frontend")) and
    ([.ports[]? | select(.protocol=="TCP" and .port==8080)] | length > 0)
  )] | length > 0
' 2>/dev/null || echo "false")

if [ "$backend_ingress_ok" = "true" ]; then
  add_check "backend-np-ingress" "true" "Ingress allows tier:frontend on TCP/8080"
else
  add_check "backend-np-ingress" "false" "Ingress rules are $(echo "$backend_np" | jq -c '.spec.ingress' 2>/dev/null); expected from tier:frontend on TCP/8080"
fi

# Check: backend-allow-frontend egress allows tier:database on TCP 5432 AND kube-system DNS on UDP+TCP 53
backend_egress_db_ok=$(echo "$backend_np" | jq -r '
  [.spec.egress[]? | select(
    ([.to[]?.podSelector.matchLabels.tier] | index("database")) and
    ([.ports[]? | select(.protocol=="TCP" and .port==5432)] | length > 0)
  )] | length > 0
' 2>/dev/null || echo "false")

backend_egress_dns_ok=$(echo "$backend_np" | jq -r '
  [.spec.egress[]? | select(
    ([.to[]?.namespaceSelector.matchLabels["kubernetes.io/metadata.name"]] | index("kube-system")) and
    ([.ports[]? | select(.protocol=="UDP" and .port==53)] | length > 0) and
    ([.ports[]? | select(.protocol=="TCP" and .port==53)] | length > 0)
  )] | length > 0
' 2>/dev/null || echo "false")

if [ "$backend_egress_db_ok" = "true" ] && [ "$backend_egress_dns_ok" = "true" ]; then
  add_check "backend-np-egress" "true" "Egress allows tier:database on TCP/5432 and kube-system DNS on UDP+TCP/53"
else
  add_check "backend-np-egress" "false" "Egress rules are $(echo "$backend_np" | jq -c '.spec.egress' 2>/dev/null); missing DB egress and/or DNS egress to kube-system"
fi

# Check: db-allow-backend-only targets tier:database, policyTypes [Ingress], ingress from tier:backend on TCP 5432
db_ok=$(echo "$db_np" | jq -r '
  (.spec.podSelector.matchLabels.tier == "database") and
  ([.spec.policyTypes[]?] | index("Ingress") != null) and
  ([.spec.ingress[]? | select(
    ([.from[]?.podSelector.matchLabels.tier] | index("backend")) and
    ([.ports[]? | select(.protocol=="TCP" and .port==5432)] | length > 0)
  )] | length > 0)
' 2>/dev/null || echo "false")

if [ "$db_ok" = "true" ]; then
  add_check "db-np-correct" "true" "db-allow-backend-only selects tier:database and allows only tier:backend on TCP/5432"
else
  add_check "db-np-correct" "false" "db-allow-backend-only spec is $(echo "$db_np" | jq -c '.spec' 2>/dev/null); expected tier:database selector, Ingress from tier:backend on TCP/5432"
fi

# Check: tiers untouched
frontend_ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment frontend -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
backend_ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment backend -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
db_ready=$(kubectl --kubeconfig "$KUBECONFIG" get deployment db -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

if [ "${frontend_ready:-0}" -ge 1 ] 2>/dev/null && [ "${backend_ready:-0}" -ge 1 ] 2>/dev/null && [ "${db_ready:-0}" -ge 1 ] 2>/dev/null; then
  add_check "tiers-untouched" "true" "frontend, backend, and db Deployments are all still Ready"
else
  add_check "tiers-untouched" "false" "readyReplicas: frontend=${frontend_ready:-0}, backend=${backend_ready:-0}, db=${db_ready:-0}, expected all >= 1"
fi

printf '{"id":"three-tier-networkpolicy-egress","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
