#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="release-canary"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pdb frontend-pdb -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete deployment frontend -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Rolling out a healthy revision 1 of frontend …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
  namespace: release-canary
  labels:
    app: frontend
spec:
  replicas: 3
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 1
      maxSurge: 1
  selector:
    matchLabels:
      app: frontend
  template:
    metadata:
      labels:
        app: frontend
    spec:
      containers:
        - name: web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/frontend -n "$NS" --timeout=120s

echo "[setup] Shipping a broken revision 2 (bad image tag, risky rollout strategy) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: frontend
  namespace: release-canary
  labels:
    app: frontend
spec:
  replicas: 3
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 2   # BUG: too permissive, takes down too many pods at once
      maxSurge: 2          # BUG: over-provisions during rollout
  selector:
    matchLabels:
      app: frontend
  template:
    metadata:
      labels:
        app: frontend
    spec:
      containers:
        - name: web
          image: nginx:1.27-alpine-doesnotexist   # BUG: bad tag, ImagePullBackOff
          ports:
            - containerPort: 80
EOF

# This revision will never fully roll out (bad tag) — don't block on it.
sleep 10

echo "[setup] Creating an over-strict PodDisruptionBudget …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: frontend-pdb
  namespace: release-canary
spec:
  minAvailable: 3   # BUG: equals full replica count, blocks any voluntary disruption
  selector:
    matchLabels:
      app: frontend
EOF

echo "[setup] Lab ready — frontend is stuck on a broken rollout (by design)."
