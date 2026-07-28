#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="helm-lab"
RELEASE="webshop"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHART_DIR="${SCRIPT_DIR}/chart"
SHARED_DIR="${SHARED_DIR:-/shared}"

echo "[setup] Publishing the chart source to the shared volume so the candidate's terminal can see it …"
rm -rf "${SHARED_DIR}/webshop-chart"
mkdir -p "${SHARED_DIR}"
cp -r "$CHART_DIR" "${SHARED_DIR}/webshop-chart"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Removing any previous release …"
helm --kubeconfig "$KUBECONFIG" uninstall "$RELEASE" -n "$NS" >/dev/null 2>&1 || true

echo "[setup] Installing revision 1 (healthy: nginx:1.25-alpine, 2 replicas) …"
helm --kubeconfig "$KUBECONFIG" install "$RELEASE" "$CHART_DIR" -n "$NS" \
  --set image.tag=1.25-alpine \
  --set replicaCount=2 \
  --set configMessage="Welcome to Webshop v1" \
  --wait --timeout 120s

echo "[setup] Upgrading to revision 2 with a bad image tag (BUG: this is the release you must fix) …"
helm --kubeconfig "$KUBECONFIG" upgrade "$RELEASE" "$CHART_DIR" -n "$NS" \
  --set image.tag=1.25-alpine-typo9999 \
  --set replicaCount=2 \
  --set configMessage="Welcome to Webshop v1" \
  --timeout 30s || true

echo "[setup] Lab ready — release ${RELEASE} is at revision 2 with a non-existent image tag (ImagePullBackOff). Revision 1 was healthy but its message is now out of date."
