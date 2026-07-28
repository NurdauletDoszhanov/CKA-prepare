#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="render-pipeline"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

echo "[setup] Creating ConfigMap render-config …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: render-config
  namespace: render-pipeline
data:
  mode: production
  version: "3"
EOF

kubectl --kubeconfig "$KUBECONFIG" delete pod render-worker -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying render-worker with a bad init-container path and a bad configMapKeyRef …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: render-worker
  namespace: render-pipeline
  labels:
    app: render-worker
spec:
  initContainers:
    - name: fetch-assets
      image: busybox:1.36
      command: ["sh", "-c", "echo ready > /tmp/ready.flag"]   # BUG: /tmp is not the shared volume
      volumeMounts:
        - name: work
          mountPath: /work
  containers:
    - name: renderer
      image: nginx:1.27-alpine
      ports:
        - containerPort: 80
      env:
        - name: SITE_MODE
          valueFrom:
            configMapKeyRef:
              name: render-config
              key: site_mode   # BUG: ConfigMap key is "mode", not "site_mode"
      volumeMounts:
        - name: work
          mountPath: /usr/share/nginx/html/work
  volumes:
    - name: work
      emptyDir: {}
EOF

echo "[setup] Lab ready — render-worker will not become Ready (by design)."
