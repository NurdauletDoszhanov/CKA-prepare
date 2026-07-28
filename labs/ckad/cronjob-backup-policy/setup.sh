#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="batch-ops"

echo "[setup] Creating namespace ${NS} …"
kubectl --kubeconfig "$KUBECONFIG" create namespace "$NS" --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -

kubectl --kubeconfig "$KUBECONFIG" delete job db-backup-manual-run -n "$NS" --ignore-not-found >/dev/null 2>&1 || true
kubectl --kubeconfig "$KUBECONFIG" delete cronjob db-backup -n "$NS" --ignore-not-found >/dev/null 2>&1 || true

echo "[setup] Deploying a misconfigured CronJob db-backup …"
kubectl --kubeconfig "$KUBECONFIG" apply -n "$NS" -f - <<'EOF'
apiVersion: batch/v1
kind: CronJob
metadata:
  name: db-backup
  namespace: batch-ops
spec:
  schedule: "*/5 * * * *"          # BUG: should be */2 * * * *
  concurrencyPolicy: Allow          # BUG: should be Forbid
  successfulJobsHistoryLimit: 5     # BUG: should be 3
  failedJobsHistoryLimit: 5         # BUG: should be 1
  jobTemplate:
    spec:
      backoffLimit: 6               # BUG: should be 2
      template:
        spec:
          restartPolicy: OnFailure  # BUG: should be Never
          containers:
            - name: backup
              image: busybox:1.28   # BUG: should be busybox:1.36
              command: ["sh", "-c", "echo not-a-real-backup"]  # BUG: wrong command
EOF

echo "[setup] Lab ready — db-backup is misconfigured (by design)."
