#!/usr/bin/env bash
set -euo pipefail

cluster_name="${K3D_CLUSTER_NAME:-exam}"
k3s_image="${K3S_IMAGE:-rancher/k3s:v1.35.5-k3s1}"
api_host="${K3D_API_HOST:-cluster}"
api_port="${K3D_API_PORT:-6550}"
kubeconfig="${KUBECONFIG:-/shared/config}"

until docker info >/dev/null 2>&1; do
  echo "waiting for docker daemon at ${DOCKER_HOST:-default}"
  sleep 2
done

k3d cluster delete "$cluster_name" >/dev/null 2>&1 || true

k3d cluster create "$cluster_name" \
  --image "$k3s_image" \
  --api-port "0.0.0.0:${api_port}" \
  --servers 1 \
  --agents 0 \
  --wait \
  --timeout 240s \
  --k3s-arg "--disable=traefik@server:*" \
  --k3s-arg "--tls-san=${api_host}@server:*"

mkdir -p "$(dirname "$kubeconfig")"
k3d kubeconfig get "$cluster_name" > "$kubeconfig"
sed -i -E "s#server: https://(0.0.0.0|127.0.0.1|localhost):${api_port}#server: https://${api_host}:${api_port}#" "$kubeconfig"
chmod 0644 "$kubeconfig"

kubectl --kubeconfig "$kubeconfig" wait --for=condition=Ready nodes --all --timeout=180s
kubectl --kubeconfig "$kubeconfig" get nodes -o wide
