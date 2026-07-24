#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="db-creds"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating Secret db-secret …"
kubectl --kubeconfig "$KUBECONFIG" create secret generic db-secret -n "$NS" \
  --from-literal=DB_USER=appuser \
  --from-literal=DB_PASS='S3cureP@ss' \
  --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pod db-client -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying db-client with a bad secretKeyRef …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: db-client
  namespace: db-creds
  labels:
    app: db-client
spec:
  containers:
    - name: client
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
      env:
        - name: DB_USER
          valueFrom:
            secretKeyRef:
              name: db-secret
              key: DB_USER
        - name: DB_PASS
          valueFrom:
            secretKeyRef:
              name: db-secret
              key: DB_PASSWORD   # BUG: no such key in db-secret, should be DB_PASS
EOF

echo "[setup] Pod seeded. It will fail with CreateContainerConfigError (by design)."
