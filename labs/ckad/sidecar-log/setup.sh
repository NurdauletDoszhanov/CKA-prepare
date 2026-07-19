#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sidecar-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pod app-pod -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Creating single-container app-pod …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: app-pod
  namespace: sidecar-lab
spec:
  containers:
    - name: app
      image: busybox:1.36
      command: ["sh", "-c", "while true; do date >> /var/log/app.log; sleep 5; done"]
      volumeMounts:
        - name: applogs
          mountPath: /var/log
  volumes:
    - name: applogs
      emptyDir: {}
  restartPolicy: Always
EOF

kubectl --kubeconfig "$KUBECONFIG" wait --for=condition=Ready pod/app-pod -n "$NS" --timeout=120s
echo "[setup] Lab ready — sidecar container is missing (by design)."
