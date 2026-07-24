#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="web-tier"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating headless Service web …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: web
  namespace: web-tier
  labels:
    app: web
spec:
  clusterIP: None
  selector:
    app: web
  ports:
    - port: 80
      targetPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" delete statefulset web -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying misconfigured StatefulSet web …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: web
  namespace: web-tier
spec:
  serviceName: web-headless  # BUG: no such Service exists, should be "web"
  replicas: 0                 # BUG: should be 3 so pods actually run
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "[setup] Lab ready — StatefulSet web has 0 replicas and a bad serviceName (by design)."
