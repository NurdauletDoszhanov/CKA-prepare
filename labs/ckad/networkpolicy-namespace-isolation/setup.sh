#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS_A="team-a-net"
NS_B="team-b-net"

echo "[setup] Creating namespaces ${NS_A} and ${NS_B} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS_A" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS_B" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete networkpolicy deny-cross-namespace -n "$NS_A" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying app-a and svc-a in ${NS_A} …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS_A" -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: app-a
  namespace: ${NS_A}
  labels:
    app: app-a
spec:
  replicas: 1
  selector:
    matchLabels:
      app: app-a
  template:
    metadata:
      labels:
        app: app-a
    spec:
      containers:
        - name: web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: svc-a
  namespace: ${NS_A}
spec:
  selector:
    app: app-a
  ports:
    - port: 80
      targetPort: 80
EOF

echo "[setup] Deploying test client-b in ${NS_B} …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS_B" -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: client-b
  namespace: ${NS_B}
  labels:
    app: client-b
spec:
  containers:
    - name: client
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/app-a -n "$NS_A" --timeout=120s

echo "[setup] Lab ready — team-a-net has no NetworkPolicy yet, so team-b-net can reach svc-a (by design)."
