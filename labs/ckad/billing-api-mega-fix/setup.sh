#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="mega-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating ConfigMap billing-config (BUG: DB_HOST is wrong) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: billing-config
  namespace: mega-lab
data:
  DB_HOST: "localhost"
EOF

echo "[setup] Creating immutable Secret billing-secret (BUG: DB_PASSWORD is wrong) …"
kubectl --kubeconfig "$KUBECONFIG" delete secret billing-secret -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: billing-secret
  namespace: mega-lab
type: Opaque
immutable: true
stringData:
  DB_PASSWORD: "changeme123"
EOF

echo "[setup] Creating decoy frontend-client Pod (tier: frontend) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: frontend-client
  namespace: mega-lab
  labels:
    tier: frontend
spec:
  containers:
    - name: client
      image: busybox:1.36
      command: ["sh", "-c", "sleep 3600"]
EOF

echo "[setup] Creating billing-api Deployment (BUG: readinessProbe checks the wrong path) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: billing-api
  namespace: mega-lab
spec:
  replicas: 2
  selector:
    matchLabels:
      tier: billing
  template:
    metadata:
      labels:
        tier: billing
    spec:
      containers:
        - name: api
          image: busybox:1.36
          command:
            - sh
            - -c
            - |
              if [ "$DB_HOST" = "billing-db" ]; then
                touch /tmp/healthy
              else
                rm -f /tmp/healthy
              fi
              while true; do sleep 5; done
          envFrom:
            - configMapRef:
                name: billing-config
            - secretRef:
                name: billing-secret
          readinessProbe:      # BUG: wrong file path, should be /tmp/healthy
            exec:
              command: ["cat", "/tmp/ready"]
            periodSeconds: 5
            failureThreshold: 3
          livenessProbe:        # correct as-is — leave alone
            exec:
              command: ["cat", "/tmp/healthy"]
            periodSeconds: 10
            failureThreshold: 3
EOF

echo "[setup] Creating NetworkPolicy billing-netpol (BUG: wrong selector label key and wrong port) …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: billing-netpol
  namespace: mega-lab
spec:
  podSelector:
    matchLabels:
      tier: billing
  policyTypes:
    - Ingress
  ingress:
    - from:
        - podSelector:
            matchLabels:
              role: frontend   # BUG: label key should be 'tier', not 'role'
      ports:
        - protocol: TCP
          port: 9090            # BUG: should be 8080
EOF

echo "[setup] Lab ready — billing-api is 0/2 Ready (bad config values + wrong probe path), Secret is wrong and immutable, NetworkPolicy is misconfigured."
