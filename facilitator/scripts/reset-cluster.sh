#!/usr/bin/env bash
set -euo pipefail

clusters=(cluster-1 cluster-2 cluster-3)
k3s_image="${K3S_IMAGE:-rancher/k3s:v1.35.5-k3s1}"
api_host="${K3D_API_HOST:-cluster}"
base_port="${K3D_API_PORT:-6550}"
kubeconfig="${KUBECONFIG:-/shared/config}"

until docker info >/dev/null 2>&1; do
  echo "waiting for docker daemon at ${DOCKER_HOST:-default}"
  sleep 2
done

existing="$(k3d cluster list -o json 2>/dev/null | jq -r '.[].name' || true)"
for name in $existing; do
  echo "[reset] Deleting existing cluster ${name} …"
  k3d cluster delete "$name" >/dev/null 2>&1 || true
done

for i in "${!clusters[@]}"; do
  name="${clusters[$i]}"
  port=$((base_port + i))
  echo "[reset] Creating cluster ${name} on port ${port} …"
  k3d cluster create "$name" \
    --image "$k3s_image" \
    --api-port "0.0.0.0:${port}" \
    --servers 1 \
    --agents 0 \
    --wait \
    --timeout 240s \
    --k3s-arg "--disable=traefik@server:*" \
    --k3s-arg "--tls-san=${api_host}@server:*"
done

mkdir -p "$(dirname "$kubeconfig")"

merge_dir="$(mktemp -d)"
trap 'rm -rf "$merge_dir"' EXIT

merge_paths=""
for i in "${!clusters[@]}"; do
  name="${clusters[$i]}"
  port=$((base_port + i))
  k3d kubeconfig get "$name" > "${merge_dir}/${name}.yaml"
  sed -i -E "s#server: https://(0.0.0.0|127.0.0.1|localhost):${port}#server: https://${api_host}:${port}#" "${merge_dir}/${name}.yaml"
  merge_paths="${merge_paths:+${merge_paths}:}${merge_dir}/${name}.yaml"
done

KUBECONFIG="$merge_paths" kubectl config view --flatten > "$kubeconfig"

for name in "${clusters[@]}"; do
  kubectl --kubeconfig "$kubeconfig" config rename-context "k3d-${name}" "$name"
done
kubectl --kubeconfig "$kubeconfig" config use-context cluster-1
chmod 0644 "$kubeconfig"

for name in "${clusters[@]}"; do
  kubectl --kubeconfig "$kubeconfig" --context "$name" wait --for=condition=Ready nodes --all --timeout=180s
  kubectl --kubeconfig "$kubeconfig" --context "$name" get nodes -o wide
done
