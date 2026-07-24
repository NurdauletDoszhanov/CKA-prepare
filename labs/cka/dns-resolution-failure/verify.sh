#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="dns-check"
DEPLOY="dns-client"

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
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"dns-resolution-failure","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: dnsPolicy is no longer "None"
dns_policy=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" \
  -o jsonpath='{.spec.template.spec.dnsPolicy}' 2>/dev/null || echo "")

if [ "$dns_policy" != "None" ]; then
  add_check "dnspolicy-fixed" "true" "dnsPolicy is now '${dns_policy:-ClusterFirst (default)}'"
else
  add_check "dnspolicy-fixed" "false" "dnsPolicy is still 'None'"
fi

# Check 3: Pods are Running and Ready
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
desired_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "0")
ready_replicas=${ready_replicas:-0}
desired_replicas=${desired_replicas:-0}

if [ "$ready_replicas" -gt 0 ] && [ "$ready_replicas" -eq "$desired_replicas" ]; then
  add_check "pods-running" "true" "All $ready_replicas pod(s) are Running and Ready"
else
  add_check "pods-running" "false" "Pods are not Ready yet ($ready_replicas/$desired_replicas)"
fi

# Check 4: DNS actually resolves in-cluster (best-effort live exec check)
dns_ok="false"
if [ "$ready_replicas" -gt 0 ]; then
  pod_name=$(kubectl --kubeconfig "$KUBECONFIG" get pods -n "$NS" -l app=dns-client \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
  if [ -n "$pod_name" ]; then
    if kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$pod_name" -- \
      nslookup echo-svc.dns-check.svc.cluster.local >/dev/null 2>&1; then
      dns_ok="true"
    fi
  fi
fi

if [ "$dns_ok" = "true" ]; then
  add_check "dns-resolves" "true" "dns-client Pod successfully resolved echo-svc via in-cluster DNS"
else
  add_check "dns-resolves" "false" "dns-client Pod could not resolve echo-svc via in-cluster DNS"
fi

printf '{"id":"dns-resolution-failure","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
