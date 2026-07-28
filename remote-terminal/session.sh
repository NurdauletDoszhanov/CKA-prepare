#!/usr/bin/env sh
set -eu

shared_kubeconfig="${SHARED_KUBECONFIG:-/home/candidate/.kube-shared/config}"
kubeconfig="${KUBECONFIG:-/home/candidate/.kube/config}"

while [ ! -s "$shared_kubeconfig" ]; do
  echo "waiting for kubeconfig at $shared_kubeconfig"
  sleep 2
done

mkdir -p "$(dirname "$kubeconfig")"
cp "$shared_kubeconfig" "$kubeconfig"
chmod 600 "$kubeconfig"

exec bash --rcfile "${HOME}/.bashrc" -i
