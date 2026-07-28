#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="mega-lab"
DEP="billing-api"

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
  printf '{"id":"billing-api-mega-fix","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
}

if ! kubectl --kubeconfig "$KUBECONFIG" get namespace "$NS" >/dev/null 2>&1; then
  add_check "namespace-exists" "false" "Namespace $NS not found"
  finish
fi
add_check "namespace-exists" "true" "Namespace $NS exists"

# Check: ConfigMap DB_HOST fixed
db_host=$(kubectl --kubeconfig "$KUBECONFIG" get configmap billing-config -n "$NS" \
  -o jsonpath='{.data.DB_HOST}' 2>/dev/null || echo "")
if [ "$db_host" = "billing-db" ]; then
  add_check "configmap-db-host-fixed" "true" "billing-config DB_HOST is billing-db"
else
  add_check "configmap-db-host-fixed" "false" "billing-config DB_HOST is '${db_host:-<unset>}', expected billing-db"
fi

# Check: Secret DB_PASSWORD fixed and still immutable
secret_json=$(kubectl --kubeconfig "$KUBECONFIG" get secret billing-secret -n "$NS" -o json 2>/dev/null || echo '{}')
db_password=$(echo "$secret_json" | jq -r '.data.DB_PASSWORD // ""' | base64 -d 2>/dev/null || echo "")
is_immutable=$(echo "$secret_json" | jq -r '.immutable // false')

if [ "$db_password" = 'Tr0ub4dor&3' ] && [ "$is_immutable" = "true" ]; then
  add_check "secret-password-fixed" "true" "billing-secret DB_PASSWORD is correct and the Secret is still immutable"
else
  add_check "secret-password-fixed" "false" "DB_PASSWORD='${db_password:-<unset>}' (expected Tr0ub4dor&3), immutable=${is_immutable} (expected true)"
fi

# Check: readinessProbe fixed to check /tmp/healthy
readiness_ok=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" -o json 2>/dev/null | jq -r '
  .spec.template.spec.containers[0].readinessProbe.exec.command == ["cat","/tmp/healthy"]
' 2>/dev/null || echo "false")
if [ "$readiness_ok" = "true" ]; then
  add_check "readiness-probe-fixed" "true" "readinessProbe execs cat /tmp/healthy"
else
  add_check "readiness-probe-fixed" "false" "readinessProbe is $(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" -o json 2>/dev/null | jq -c '.spec.template.spec.containers[0].readinessProbe')"
fi

# Check: livenessProbe left correct (untouched)
liveness_ok=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" -o json 2>/dev/null | jq -r '
  .spec.template.spec.containers[0].livenessProbe as $p |
  ($p != null) and
  ($p.exec.command == ["cat","/tmp/healthy"]) and
  ($p.periodSeconds == 10) and
  ($p.failureThreshold == 3)
' 2>/dev/null || echo "false")
if [ "$liveness_ok" = "true" ]; then
  add_check "liveness-probe-intact" "true" "livenessProbe still execs cat /tmp/healthy with periodSeconds=10, failureThreshold=3"
else
  add_check "liveness-probe-intact" "false" "livenessProbe is $(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" -o json 2>/dev/null | jq -c '.spec.template.spec.containers[0].livenessProbe')"
fi

# Check: NetworkPolicy fixed (correct selector label and port)
netpol_ok=$(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy billing-netpol -n "$NS" -o json 2>/dev/null | jq -r '
  (.spec.podSelector.matchLabels.tier == "billing") and
  (.spec.policyTypes == ["Ingress"]) and
  (.spec.ingress[0].from[0].podSelector.matchLabels.tier == "frontend") and
  (.spec.ingress[0].ports[0].port == 8080)
' 2>/dev/null || echo "false")
if [ "$netpol_ok" = "true" ]; then
  add_check "networkpolicy-fixed" "true" "billing-netpol allows tier=frontend on TCP 8080 into tier=billing"
else
  add_check "networkpolicy-fixed" "false" "billing-netpol spec is $(kubectl --kubeconfig "$KUBECONFIG" get networkpolicy billing-netpol -n "$NS" -o json 2>/dev/null | jq -c '.spec')"
fi

# Check: Deployment fully rolled out and Ready (proves the config fix was picked up via a restart)
ready_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" \
  -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
desired_replicas=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEP" -n "$NS" \
  -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "2")

if [ "${ready_replicas:-0}" = "${desired_replicas:-2}" ] && [ "${ready_replicas:-0}" != "0" ]; then
  add_check "deployment-ready" "true" "billing-api is ${ready_replicas}/${desired_replicas} Ready"
else
  add_check "deployment-ready" "false" "billing-api is ${ready_replicas:-0}/${desired_replicas:-2} Ready"
fi

finish
