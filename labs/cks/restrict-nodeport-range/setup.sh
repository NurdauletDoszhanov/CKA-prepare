#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="payments-internal"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml \
  | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying ledger-api backend and its Services (one over-exposed via NodePort) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: ledger-api
  namespace: payments-internal
  labels:
    app: ledger-api
spec:
  replicas: 1
  selector:
    matchLabels:
      app: ledger-api
  template:
    metadata:
      labels:
        app: ledger-api
    spec:
      containers:
        - name: ledger-api
          image: nginx:1.27-alpine
          ports:
            - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: ledger-api-front
  namespace: payments-internal
  labels:
    app: ledger-api
spec:
  type: ClusterIP
  selector:
    app: ledger-api
  ports:
    - port: 8080
      targetPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: ledger-api-svc
  namespace: payments-internal
  labels:
    app: ledger-api
spec:
  # BUG: type NodePort needlessly exposes this internal-only API on every
  # node's network interface — nothing external should reach it.
  type: NodePort
  selector:
    app: ledger-api
  ports:
    - port: 8080
      targetPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/ledger-api -n "$NS" --timeout=120s
echo "[setup] Lab ready — ledger-api-svc is exposed via NodePort (should be ClusterIP)."
