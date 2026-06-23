#!/usr/bin/env bash
set -euo pipefail

# ── Phase 2 lab: svc-selector ──────────────────────────────────────
# Creates a Deployment (app: web-app) and a Service whose selector is
# intentionally wrong (app: webapp).  The candidate must fix the
# Service so its selector matches the Pod labels.
# ────────────────────────────────────────────────────────────────────

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="default"

echo "[setup] Creating Deployment web-app …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-app
  namespace: default
  labels:
    app: web-app
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web-app
  template:
    metadata:
      labels:
        app: web-app
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

echo "[setup] Creating Service web-app-svc with WRONG selector …"
kubectl --kubeconfig "$KUBECONFIG" apply -f - <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: web-app-svc
  namespace: default
spec:
  selector:
    app: webapp          # ← BUG: should be "web-app"
  ports:
    - protocol: TCP
      port: 80
      targetPort: 80
EOF

echo "[setup] Waiting for Deployment rollout …"
kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/web-app \
  --namespace "$NS" --timeout=120s

echo "[setup] Lab ready — Service has 0 endpoints (by design)."
