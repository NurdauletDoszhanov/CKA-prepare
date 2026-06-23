#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="quota-check"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying mem-stress application …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mem-stress
  namespace: quota-check
  labels:
    app: mem-stress
spec:
  replicas: 1
  selector:
    matchLabels:
      app: mem-stress
  template:
    metadata:
      labels:
        app: mem-stress
    spec:
      containers:
        - name: stress-container
          image: polinux/stress:1.0.4
          command: ["stress"]
          args: ["--vm", "1", "--vm-bytes", "80M", "--vm-hang", "0"]
          resources:
            requests:
              memory: "40Mi"
              cpu: "100m"
            limits:
              memory: "50Mi"          # ← BUG: Will cause OOMKilled since container allocates 80M
              cpu: "200m"
EOF

echo "[setup] Deployment seeded. Wait, it will fail to start (by design)."
