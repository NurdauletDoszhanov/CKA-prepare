#!/usr/bin/env bash
set -euo pipefail

clusters=(cluster-1 cluster-2 cluster-3)
api_host="${K3D_API_HOST:-cluster}"
base_port="${K3D_API_PORT:-6550}"
kubeconfig="${KUBECONFIG:-/shared/config}"

until docker info >/dev/null 2>&1; do
  echo "waiting for docker daemon at ${DOCKER_HOST:-default}"
  sleep 2
done

for name in "${clusters[@]}"; do
  if ! k3d cluster list "$name" >/dev/null 2>&1; then
    exec /usr/src/facilitator/scripts/reset-cluster.sh
  fi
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
done
