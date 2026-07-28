#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="batch-ops"
CJ="db-backup"
MANUAL_JOB="db-backup-manual-run"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  checks=$(printf '%s' "$checks" | sed "s/]$//")
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

if kubectl --kubeconfig "$KUBECONFIG" get cronjob "$CJ" -n "$NS" >/dev/null 2>&1; then
  add_check "cronjob-exists" "true" "CronJob $CJ exists in $NS"
else
  add_check "cronjob-exists" "false" "CronJob $CJ not found in $NS"
  printf '{"id":"cronjob-backup-policy","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

cj_json=$(kubectl --kubeconfig "$KUBECONFIG" get cronjob "$CJ" -n "$NS" -o json 2>/dev/null || echo '{}')

schedule=$(echo "$cj_json" | jq -r '.spec.schedule // ""')
concurrency=$(echo "$cj_json" | jq -r '.spec.concurrencyPolicy // ""')

if [ "$schedule" = "*/2 * * * *" ] && [ "$concurrency" = "Forbid" ]; then
  add_check "schedule-and-concurrency" "true" "schedule='*/2 * * * *', concurrencyPolicy=Forbid"
else
  add_check "schedule-and-concurrency" "false" "schedule='${schedule}', concurrencyPolicy='${concurrency}', expected '*/2 * * * *' / Forbid"
fi

success_hist=$(echo "$cj_json" | jq -r '.spec.successfulJobsHistoryLimit // -1')
failed_hist=$(echo "$cj_json" | jq -r '.spec.failedJobsHistoryLimit // -1')

if [ "$success_hist" = "3" ] && [ "$failed_hist" = "1" ]; then
  add_check "history-limits" "true" "successfulJobsHistoryLimit=3, failedJobsHistoryLimit=1"
else
  add_check "history-limits" "false" "successfulJobsHistoryLimit=${success_hist}, failedJobsHistoryLimit=${failed_hist}, expected 3/1"
fi

restart_policy=$(echo "$cj_json" | jq -r '.spec.jobTemplate.spec.template.spec.restartPolicy // ""')
backoff=$(echo "$cj_json" | jq -r '.spec.jobTemplate.spec.backoffLimit // -1')

if [ "$restart_policy" = "Never" ] && [ "$backoff" = "2" ]; then
  add_check "job-template-policy" "true" "restartPolicy=Never, backoffLimit=2"
else
  add_check "job-template-policy" "false" "restartPolicy=${restart_policy}, backoffLimit=${backoff}, expected Never/2"
fi

image=$(echo "$cj_json" | jq -r '.spec.jobTemplate.spec.template.spec.containers[0].image // ""')
command=$(echo "$cj_json" | jq -c '.spec.jobTemplate.spec.template.spec.containers[0].command // []')

if [ "$image" = "busybox:1.36" ] && echo "$command" | grep -q 'backup-complete'; then
  add_check "container-image-command" "true" "image=busybox:1.36, command produces backup-complete"
else
  add_check "container-image-command" "false" "image=${image}, command=${command}, expected busybox:1.36 running a command that echoes backup-complete"
fi

# Check: a manually-triggered Job actually completed successfully
if kubectl --kubeconfig "$KUBECONFIG" get job "$MANUAL_JOB" -n "$NS" >/dev/null 2>&1; then
  succeeded=$(kubectl --kubeconfig "$KUBECONFIG" get job "$MANUAL_JOB" -n "$NS" \
    -o jsonpath='{.status.succeeded}' 2>/dev/null || echo "0")
  if [ "${succeeded:-0}" -ge 1 ] 2>/dev/null; then
    add_check "manual-run-succeeded" "true" "Job $MANUAL_JOB completed successfully"
  else
    add_check "manual-run-succeeded" "false" "Job $MANUAL_JOB exists but has not succeeded yet (succeeded=${succeeded:-0})"
  fi
else
  add_check "manual-run-succeeded" "false" "Job $MANUAL_JOB not found — trigger it with 'kubectl create job $MANUAL_JOB --from=cronjob/$CJ -n $NS'"
fi

printf '{"id":"cronjob-backup-policy","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
