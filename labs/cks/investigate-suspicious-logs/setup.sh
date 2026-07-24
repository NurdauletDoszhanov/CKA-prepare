#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="auth-service"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Removing any previous login-gateway Pod (idempotency) …"
kubectl --kubeconfig "$KUBECONFIG" delete pod login-gateway -n "$NS" --ignore-not-found --now >/dev/null 2>&1 || true

echo "[setup] Deploying login-gateway with a planted suspicious log line …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: login-gateway
  namespace: auth-service
  labels:
    app: login-gateway
spec:
  restartPolicy: Never
  containers:
    - name: login-gateway
      image: busybox:1.36
      command:
        - sh
        - -c
        - |
          echo "INFO: login-gateway starting up"
          echo "INFO: loaded auth config from /etc/auth/config.yaml"
          echo "INFO: listening on port 8443"
          echo "WARN: retrying connection to session-store (attempt 1)"
          echo "SECURITY_ALERT: unauthorized access attempt from 203.0.113.77"
          echo "INFO: request rejected, continuing normal operation"
          echo "INFO: heartbeat ok"
          sleep 3600
EOF

kubectl --kubeconfig "$KUBECONFIG" wait --for=condition=Ready pod/login-gateway -n "$NS" --timeout=60s || true
echo "[setup] Lab ready — inspect login-gateway logs to find the suspicious IP."
