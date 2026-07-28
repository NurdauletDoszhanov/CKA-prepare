#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="secure-config"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating ConfigMaps app-config and app-config-override …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config
  namespace: secure-config
data:
  MODE: standard
  TIMEOUT: "30"
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: app-config-override
  namespace: secure-config
data:
  MODE: override
EOF

kubectl --kubeconfig "$KUBECONFIG" delete secret app-secret -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Creating immutable Secret app-secret with a placeholder API_KEY …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: app-secret
  namespace: secure-config
type: Opaque
immutable: true
stringData:
  API_KEY: placeholder-value   # BUG: must be rotated to prod-key-9f8a
EOF

kubectl --kubeconfig "$KUBECONFIG" delete deployment api -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying api with a broken envFrom (wrong order, wrong Secret name, no resources) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: secure-config
  labels:
    app: api
spec:
  replicas: 1
  selector:
    matchLabels:
      app: api
  template:
    metadata:
      labels:
        app: api
    spec:
      containers:
        - name: api
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          envFrom:
            - configMapRef:
                name: app-config-override   # BUG: wrong order, override should come LAST
            - configMapRef:
                name: app-config
            - secretRef:
                name: app-secrets            # BUG: no such Secret (real one is app-secret)
EOF

echo "[setup] Lab ready — api is stuck in CreateContainerConfigError with wrong MODE precedence (by design)."
