#!/usr/bin/env sh
set -eu

kubeconfig="${KUBECONFIG:-/home/candidate/.kube/config}"

while [ ! -s "$kubeconfig" ]; do
  echo "waiting for kubeconfig at $kubeconfig"
  sleep 2
done

exec bash --rcfile "${HOME}/.bashrc" -i
