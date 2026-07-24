#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="team-quota"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Applying ResourceQuota team-quota …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ResourceQuota
metadata:
  name: team-quota
  namespace: team-quota
spec:
  hard:
    limits.cpu: "1"
    limits.memory: 512Mi
EOF

kubectl --kubeconfig "$KUBECONFIG" delete deployment api -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying api with replicas x limits that exceed the quota …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: api
  namespace: team-quota
  labels:
    app: api
spec:
  replicas: 4   # BUG: 4 x (300m/256Mi) = 1200m CPU / 1024Mi memory, over the quota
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
          resources:
            requests:
              cpu: 100m
              memory: 128Mi
            limits:
              cpu: 300m
              memory: 256Mi
EOF

# Give the controller a moment to attempt Pod creation and hit the quota wall.
sleep 5

echo "[setup] Lab ready — Deployment api cannot fully schedule under the quota (by design)."
