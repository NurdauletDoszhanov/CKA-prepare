#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="sched-fail"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying web-front with unschedulable resource requests …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-front
  namespace: sched-fail
  labels:
    app: web-front
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web-front
  template:
    metadata:
      labels:
        app: web-front
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          resources:
            requests:
              cpu: "10"       # ← BUG: no single node has 10 CPUs available, pods stay Pending
              memory: "32Gi"  # ← BUG: no single node has 32Gi memory available
EOF

echo "[setup] Deployment seeded. Pods will remain Pending (by design)."
