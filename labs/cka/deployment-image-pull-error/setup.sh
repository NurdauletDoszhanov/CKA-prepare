#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="image-fix"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying webshop with a nonexistent image tag …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: webshop
  namespace: image-fix
  labels:
    app: webshop
spec:
  replicas: 2
  selector:
    matchLabels:
      app: webshop
  template:
    metadata:
      labels:
        app: webshop
    spec:
      containers:
        - name: nginx
          image: nginx:1.99-does-not-exist   # ← BUG: tag does not exist, causes ImagePullBackOff
          ports:
            - containerPort: 80
EOF

echo "[setup] Deployment seeded. Pods will show ImagePullBackOff (by design)."
