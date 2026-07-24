#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
CSR="jdoe-csr"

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

# Check 1: CSR exists
if kubectl --kubeconfig "$KUBECONFIG" get csr "$CSR" >/dev/null 2>&1; then
  add_check "csr-exists" "true" "CSR $CSR exists"
else
  add_check "csr-exists" "false" "CSR $CSR not found"
  printf '{"id":"csr-approve","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2: signerName untouched
signer=$(kubectl --kubeconfig "$KUBECONFIG" get csr "$CSR" -o jsonpath='{.spec.signerName}' 2>/dev/null || echo "")

if [ "$signer" = "kubernetes.io/kube-apiserver-client" ]; then
  add_check "signer-unchanged" "true" "signerName is unchanged (kubernetes.io/kube-apiserver-client)"
else
  add_check "signer-unchanged" "false" "signerName is '${signer:-<unset>}', expected kubernetes.io/kube-apiserver-client"
fi

# Check 3: Approved condition is set to True
approved_status=$(kubectl --kubeconfig "$KUBECONFIG" get csr "$CSR" \
  -o jsonpath='{.status.conditions[?(@.type=="Approved")].status}' 2>/dev/null || echo "")

if [ "$approved_status" = "True" ]; then
  add_check "csr-approved" "true" "CSR $CSR has condition Approved=True"
else
  add_check "csr-approved" "false" "CSR $CSR does not have condition Approved=True"
fi

# Check 4: Not denied
denied_status=$(kubectl --kubeconfig "$KUBECONFIG" get csr "$CSR" \
  -o jsonpath='{.status.conditions[?(@.type=="Denied")].status}' 2>/dev/null || echo "")

if [ "$denied_status" != "True" ]; then
  add_check "csr-not-denied" "true" "CSR $CSR was not denied"
else
  add_check "csr-not-denied" "false" "CSR $CSR was denied"
fi

printf '{"id":"csr-approve","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
