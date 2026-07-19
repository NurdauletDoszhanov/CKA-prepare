#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="batch-lab"
JOB="pi-job"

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

if kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" >/dev/null 2>&1; then
  add_check "job-exists" "true" "Job $JOB exists"
else
  add_check "job-exists" "false" "Job $JOB not found"
  printf '{"id":"job-batch","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

image=$(kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo "")

if echo "$image" | grep -q 'perl'; then
  add_check "image" "true" "Job uses perl image ($image)"
else
  add_check "image" "false" "Image is ${image:-<missing>}, expected perl"
fi

completions=$(kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" \
  -o jsonpath='{.spec.completions}' 2>/dev/null || echo "")
parallelism=$(kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" \
  -o jsonpath='{.spec.parallelism}' 2>/dev/null || echo "")

if [ "$completions" = "1" ] && [ "$parallelism" = "1" ]; then
  add_check "batch-settings" "true" "completions=1 and parallelism=1"
else
  add_check "batch-settings" "false" "completions=${completions:-<default>} parallelism=${parallelism:-<default>}, expected 1/1"
fi

backoff=$(kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" \
  -o jsonpath='{.spec.backoffLimit}' 2>/dev/null || echo "")

if [ "$backoff" = "3" ]; then
  add_check "backoff-limit" "true" "backoffLimit is 3"
else
  add_check "backoff-limit" "false" "backoffLimit is ${backoff:-<default>}, expected 3"
fi

succeeded=$(kubectl --kubeconfig "$KUBECONFIG" get job "$JOB" -n "$NS" \
  -o jsonpath='{.status.succeeded}' 2>/dev/null || echo "0")

if [ "${succeeded:-0}" -ge 1 ]; then
  add_check "job-complete" "true" "Job completed successfully"
else
  add_check "job-complete" "false" "Job has not succeeded yet (succeeded=${succeeded:-0})"
fi

printf '{"id":"job-batch","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
