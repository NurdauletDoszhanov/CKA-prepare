#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="team-a-net"
NP="deny-cross-namespace"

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

# Check 1: NetworkPolicy exists
if kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" >/dev/null 2>&1; then
  add_check "policy-exists" "true" "NetworkPolicy $NP exists in $NS"
else
  add_check "policy-exists" "false" "NetworkPolicy $NP not found in $NS"
  printf '{"id":"networkpolicy-namespace-isolation","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

np_json=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" -o json 2>/dev/null || echo '{}')

# Check 2: policyTypes includes Ingress
has_ingress_type=$(echo "$np_json" | jq -r '[.spec.policyTypes[]?] | index("Ingress") != null' 2>/dev/null || echo "false")

if [ "$has_ingress_type" = "true" ]; then
  add_check "policy-types-ingress" "true" "policyTypes includes Ingress"
else
  add_check "policy-types-ingress" "false" "policyTypes is $(echo "$np_json" | jq -c '.spec.policyTypes' 2>/dev/null), expected to include Ingress"
fi

# Check 3: podSelector is empty (applies to every Pod in the namespace)
selector_empty=$(echo "$np_json" | jq -r '(.spec.podSelector // {}) == {} or ((.spec.podSelector.matchLabels // {}) == {} and (.spec.podSelector.matchExpressions // []) == [])' 2>/dev/null || echo "false")

if [ "$selector_empty" = "true" ]; then
  add_check "pod-selector-all" "true" "podSelector is empty, so the policy applies to all Pods in $NS"
else
  add_check "pod-selector-all" "false" "podSelector is $(echo "$np_json" | jq -c '.spec.podSelector' 2>/dev/null), expected an empty selector"
fi

# Check 4: ingress allows only same-namespace pods (podSelector present, no namespaceSelector)
same_ns_only=$(echo "$np_json" | jq -r '
  [.spec.ingress[]?.from[]?] as $froms |
  ($froms | length) > 0 and
  ([$froms[] | select(.namespaceSelector != null)] | length) == 0 and
  ([$froms[] | select(.podSelector != null)] | length) > 0
' 2>/dev/null || echo "false")

if [ "$same_ns_only" = "true" ]; then
  add_check "ingress-same-namespace-only" "true" "Ingress 'from' rules use only podSelector (no namespaceSelector), restricting to same-namespace Pods"
else
  add_check "ingress-same-namespace-only" "false" "Ingress rules are $(echo "$np_json" | jq -c '.spec.ingress' 2>/dev/null); expected from entries with podSelector and no namespaceSelector"
fi

printf '{"id":"networkpolicy-namespace-isolation","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
