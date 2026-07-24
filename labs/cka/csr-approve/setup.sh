#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
# CertificateSigningRequest objects are cluster-scoped, so this namespace is
# only created for consistency with the other labs' housekeeping and isn't
# referenced by the CSR object itself.
NS="csr-approve-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Resetting jdoe-csr to a fresh Pending state …"
kubectl --kubeconfig "$KUBECONFIG" delete csr jdoe-csr --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Creating CertificateSigningRequest jdoe-csr (Pending) …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: jdoe-csr
spec:
  request: LS0tLS1CRUdJTiBDRVJUSUZJQ0FURSBSRVFVRVNULS0tLS0KTUlJQ1p6Q0NBVThDQVFBd0lqRU5NQXNHQTFVRUF3d0VhbVJ2WlRFUk1BOEdBMVVFQ2d3SVlYQndMV1JsZG5NdwpnZ0VpTUEwR0NTcUdTSWIzRFFFQkFRVUFBNElCRHdBd2dnRUtBb0lCQVFDZDhxK2JCSEttcFNlekl2UGpYOVFZCmhTeVNrRElRUXRCVm9kRVVuUS9tMmIwZFp0TUFqU1F1RDhoQkVmU3ZETVZzbVJVSjN3bUxsVTEvS2R4MWlyZG8KT2JzbXZTdVkzVFpGWCtUai93amNGOFVueGhKbG5jZm83dlBRd1M1aU9lai92WEREUEM4RHlBRkhiYzFoZ3YyQgpLNXp3NEd0SXNseGVVVnFhZEg2cmpRWU5oa3FwbWJiSmVuZWJwK3BMamZZQ3VObTRqL1o1aVhOT1VydWQvUVE3CnN0NWVFMGQrb1VPVnVreXdCdzRCQVhwdE5nQlR3ZlV4aXJ6UHBjOEIxeExMdUpBT3RUdVdsVjQ4bEcyREhkRUgKY2pFZW8vV2RjcGFsWTNCMk1vZ3dtbnZLSVpQVEY3OEZOMEthRjNwT3B5a21MUnNHb0JZcFdXdXAyYUJWUmYrRApBZ01CQUFHZ0FEQU5CZ2txaGtpRzl3MEJBUXNGQUFPQ0FRRUFIUFcvUkRlcGZrelA0cDY3eXVoY3hqWEtudFZmCnpyZS9CTXFOWEsrVVIrOUZQZldnbWN4ZVptRVFNeklKR0I2aStkNjkrSFBRc2RlbXIrR2VRMmxiaUliYnBJcmEKanhRWTFMc201b3hLQk1JMHVYL3VhR0s3aTAxZnBOdnFVdjY1RDYxMTNXRVE2cW5BNE5WNytWd3JUN2lBTkpNZAoyRnRXZE0zQUkvZnZ4SWhXYzBsQUF1dUQvOVNGaEg4WTR2Y2Q5RVl6UWxTdTlsOUM4eVVKM0ZLU3lnc015OHN3Cmx2ZTJ6ckc3WFVTa3VYSlp4MmhWNUh0QlZPSVlma0tweXdhbnRONjZiZmxweloySzJmd3p2SG5qZzZGVGtMcU0KZVBDZFFJRnZuNTlaZWdXaWJVV3MrN01xTDJUbG9FbnNTY0J6RzQwaHE5cyt1Z2I5RzNaNU13WVAzQT09Ci0tLS0tRU5EIENFUlRJRklDQVRFIFJFUVVFU1QtLS0tLQo=
  signerName: kubernetes.io/kube-apiserver-client
  usages:
    - client auth
EOF

echo "[setup] CSR jdoe-csr created and Pending (by design)."
