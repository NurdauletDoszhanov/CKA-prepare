#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="reporting"
NP="report-generator-egress"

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
  add_check "networkpolicy-exists" "true" "NetworkPolicy $NP exists"
else
  add_check "networkpolicy-exists" "false" "NetworkPolicy $NP not found"
  printf '{"id":"default-deny-egress","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

np_json=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy "$NP" -n "$NS" -o json 2>/dev/null || echo "{}")

selector=$(printf '%s' "$np_json" | jq -r '.spec.podSelector.matchLabels.app // ""')
policy_types=$(printf '%s' "$np_json" | jq -r '.spec.policyTypes // [] | join(",")')

if [ "$selector" = "report-generator" ] && printf '%s' "$policy_types" | grep -q "Egress"; then
  add_check "targets-correct-pods" "true" "Selects app=report-generator with policyTypes including Egress"
else
  add_check "targets-correct-pods" "false" "podSelector=${selector:-none}, policyTypes=${policy_types:-none}"
fi

dns_ok=$(printf '%s' "$np_json" | jq -r '
  [.spec.egress[]? | select(.to == null or (.to | length) == 0) | .ports[]? | select(.port == 53)] | length >= 2
')

if [ "$dns_ok" = "true" ]; then
  add_check "dns-egress-allowed" "true" "Egress allows port 53 (UDP and TCP) for DNS"
else
  add_check "dns-egress-allowed" "false" "Egress rule for DNS (port 53 UDP+TCP) not found"
fi

metrics_ok=$(printf '%s' "$np_json" | jq -r '
  [.spec.egress[]?
    | select(.to != null and ([.to[]?.podSelector.matchLabels.app] | index("metrics-store")))
    | .ports[]? | select(.port == 9090)
  ] | length >= 1
')

if [ "$metrics_ok" = "true" ]; then
  add_check "metrics-store-egress-allowed" "true" "Egress allows TCP 9090 to app=metrics-store"
else
  add_check "metrics-store-egress-allowed" "false" "Egress rule for metrics-store TCP 9090 not found"
fi

printf '{"id":"default-deny-egress","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
