#!/usr/bin/env bash
set -euo pipefail

cluster_name="${K3D_CLUSTER_NAME:-exam}"
kubeconfig="${KUBECONFIG:-/shared/config}"

until docker info >/dev/null 2>&1; do
  echo "waiting for docker daemon at ${DOCKER_HOST:-default}"
  sleep 2
done

if k3d cluster list "$cluster_name" >/dev/null 2>&1; then
  mkdir -p "$(dirname "$kubeconfig")"
  k3d kubeconfig get "$cluster_name" > "$kubeconfig"
  sed -i -E "s#server: https://(0.0.0.0|127.0.0.1|localhost):${K3D_API_PORT:-6550}#server: https://${K3D_API_HOST:-cluster}:${K3D_API_PORT:-6550}#" "$kubeconfig"
  chmod 0644 "$kubeconfig"
  kubectl --kubeconfig "$kubeconfig" wait --for=condition=Ready nodes --all --timeout=180s
  exit 0
fi

exec /usr/src/facilitator/scripts/reset-cluster.sh
