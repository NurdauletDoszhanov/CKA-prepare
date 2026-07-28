#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="observability-lab"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete pod flaky-api -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying flaky-api with CRASH=true and broken probes …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: flaky-api
  namespace: observability-lab
  labels:
    app: flaky-api
spec:
  containers:
    - name: api
      image: busybox:1.36
      command:
        - sh
        - -c
        - |
          if [ "$CRASH" = "true" ]; then
            echo "fatal: missing CONFIG_READY" >&2
            exit 1
          fi
          touch /tmp/healthy
          while true; do sleep 5; done
      env:
        - name: CRASH
          value: "true"   # BUG: should be "false" so the container stops crashing
      readinessProbe:      # BUG: wrong probe type/port, container doesn't serve HTTP
        httpGet:
          path: /
          port: 8080
        periodSeconds: 5
      livenessProbe:        # BUG: checks the wrong file path
        exec:
          command: ["cat", "/tmp/unhealthy"]
        periodSeconds: 10
        failureThreshold: 3
      # BUG: startupProbe is missing entirely
EOF

echo "[setup] Letting it crash-loop a few times so --previous logs exist …"
sleep 20

echo "[setup] Lab ready — flaky-api is CrashLoopBackOff (by design)."
