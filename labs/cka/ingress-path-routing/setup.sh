#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ingress-demo"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Deploying blue-app / blue-svc …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: blue-content
  namespace: ingress-demo
data:
  index.html: |
    <html><body><h1>BLUE APP</h1></body></html>
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: blue-app
  namespace: ingress-demo
  labels:
    app: blue-app
spec:
  replicas: 1
  selector:
    matchLabels:
      app: blue-app
  template:
    metadata:
      labels:
        app: blue-app
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          volumeMounts:
            - name: content
              mountPath: /usr/share/nginx/html
      volumes:
        - name: content
          configMap:
            name: blue-content
---
apiVersion: v1
kind: Service
metadata:
  name: blue-svc
  namespace: ingress-demo
spec:
  selector:
    app: blue-app
  ports:
    - protocol: TCP
      port: 80
      targetPort: 80
EOF

echo "[setup] Deploying green-app / green-svc …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: green-content
  namespace: ingress-demo
data:
  index.html: |
    <html><body><h1>GREEN APP</h1></body></html>
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: green-app
  namespace: ingress-demo
  labels:
    app: green-app
spec:
  replicas: 1
  selector:
    matchLabels:
      app: green-app
  template:
    metadata:
      labels:
        app: green-app
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          volumeMounts:
            - name: content
              mountPath: /usr/share/nginx/html
      volumes:
        - name: content
          configMap:
            name: green-content
---
apiVersion: v1
kind: Service
metadata:
  name: green-svc
  namespace: ingress-demo
spec:
  selector:
    app: green-app
  ports:
    - protocol: TCP
      port: 80
      targetPort: 80
EOF

echo "[setup] Creating Ingress site-ingress with a broken /green path …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: site-ingress
  namespace: ingress-demo
spec:
  rules:
    - http:
        paths:
          - path: /blue
            pathType: Prefix
            backend:
              service:
                name: blue-svc
                port:
                  number: 80
          - path: /green
            pathType: Prefix
            backend:
              service:
                name: blue-svc   # ← BUG: should be green-svc
                port:
                  number: 80
EOF

echo "[setup] Waiting for blue-app / green-app rollouts …"
kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/blue-app -n "$NS" --timeout=120s
kubectl --kubeconfig "$KUBECONFIG" rollout status deployment/green-app -n "$NS" --timeout=120s

echo "[setup] Lab ready — /green currently routes to blue-svc (by design)."
