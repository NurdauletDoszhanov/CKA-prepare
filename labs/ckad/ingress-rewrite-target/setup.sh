#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ingress-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying web, web-svc, and an Ingress missing the rewrite annotation …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: ingress-lab
  labels:
    app: web
spec:
  replicas: 1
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
---
apiVersion: v1
kind: Service
metadata:
  name: web-svc
  namespace: ingress-lab
spec:
  selector:
    app: web
  ports:
    - port: 80
      targetPort: 80
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: web-ingress
  namespace: ingress-lab
  # BUG: missing nginx.ingress.kubernetes.io/rewrite-target annotation,
  # so requests to /app/* are forwarded to the backend unchanged.
spec:
  rules:
    - http:
        paths:
          - path: /app
            pathType: Prefix
            backend:
              service:
                name: web-svc
                port:
                  number: 80
EOF

kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/web -n "$NS" --timeout=120s

echo "[setup] Lab ready — Ingress web-ingress is missing the rewrite-target annotation (by design)."
