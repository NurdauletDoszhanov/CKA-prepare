#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="db-creds"
POD="db-client"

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

# Check 1: Pod exists
if kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" >/dev/null 2>&1; then
  add_check "pod-exists" "true" "Pod $POD exists in $NS"
else
  add_check "pod-exists" "false" "Pod $POD not found in $NS"
  printf '{"id":"secret-env-mount","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: Secret db-secret is untouched with expected keys
secret_keys=$(kubectl --kubeconfig "$KUBECONFIG" get secret db-secret -n "$NS" -o json 2>/dev/null \
  | jq -r '.data | keys | sort | join(",")' 2>/dev/null || echo "")

if [ "$secret_keys" = "DB_PASS,DB_USER" ]; then
  add_check "secret-untouched" "true" "Secret db-secret still has keys DB_USER, DB_PASS"
else
  add_check "secret-untouched" "false" "Secret db-secret keys are [${secret_keys:-<missing>}], expected DB_PASS,DB_USER"
fi

# Check 3: env var secretKeyRefs point at the correct secret + keys
db_user_ref=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.containers[0].env[] | select(.name=="DB_USER") | .valueFrom.secretKeyRef.name + "/" + .valueFrom.secretKeyRef.key' 2>/dev/null || echo "")
db_pass_ref=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o json 2>/dev/null \
  | jq -r '.spec.containers[0].env[] | select(.name=="DB_PASS") | .valueFrom.secretKeyRef.name + "/" + .valueFrom.secretKeyRef.key' 2>/dev/null || echo "")

if [ "$db_user_ref" = "db-secret/DB_USER" ] && [ "$db_pass_ref" = "db-secret/DB_PASS" ]; then
  add_check "secret-ref-correct" "true" "DB_USER and DB_PASS both reference db-secret with correct keys"
else
  add_check "secret-ref-correct" "false" "DB_USER ref=${db_user_ref:-<missing>}, DB_PASS ref=${db_pass_ref:-<missing>}, expected db-secret/DB_USER and db-secret/DB_PASS"
fi

# Check 4: Pod is Running and Ready
phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
ready=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$POD" -n "$NS" -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null || echo "false")

if [ "$phase" = "Running" ] && [ "$ready" = "true" ]; then
  add_check "pod-ready" "true" "Pod $POD is Running and Ready"
else
  add_check "pod-ready" "false" "Pod $POD phase=${phase:-<unknown>}, ready=${ready:-false}"
fi

printf '{"id":"secret-env-mount","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
