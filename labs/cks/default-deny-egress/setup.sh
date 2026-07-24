#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="reporting"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Removing any previous egress NetworkPolicy attempt (idempotency) …"
kubectl --kubeconfig "$KUBECONFIG" delete networkpolicy report-generator-egress -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying report-generator and metrics-store with unrestricted egress (BUG: no NetworkPolicy) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: report-generator
  namespace: reporting
  labels:
    app: report-generator
spec:
  replicas: 1
  selector:
    matchLabels:
      app: report-generator
  template:
    metadata:
      labels:
        app: report-generator
    spec:
      containers:
        - name: report-generator
          image: nginx:1.27-alpine
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: metrics-store
  namespace: reporting
  labels:
    app: metrics-store
spec:
  replicas: 1
  selector:
    matchLabels:
      app: metrics-store
  template:
    metadata:
      labels:
        app: metrics-store
    spec:
      containers:
        - name: metrics-store
          image: nginx:1.27-alpine
          ports:
            - containerPort: 9090
---
apiVersion: v1
kind: Service
metadata:
  name: metrics-store
  namespace: reporting
  labels:
    app: metrics-store
spec:
  selector:
    app: metrics-store
  ports:
    - port: 9090
      targetPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/report-generator -n "$NS" --timeout=120s
kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/metrics-store -n "$NS" --timeout=120s
echo "[setup] Lab ready — report-generator currently has unrestricted egress."
