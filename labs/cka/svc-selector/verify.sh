#!/usr/bin/env bash
set -euo pipefail

# ── Verify: svc-selector ───────────────────────────────────────────
# Checks:
#   1. Service web-app-svc exists
#   2. Its selector matches the Deployment Pod labels (app: web-app)
#   3. At least one endpoint is associated with the Service
#
# Output: single-line JSON matching the grading schema:
#   { id, score, max, checks: [{ name, pass, detail }] }
# ────────────────────────────────────────────────────────────────────

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="default"
SVC="web-app-svc"
EXPECTED_SELECTOR="app=web-app"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  checks=$(printf '%s' "$checks" | sed "s/]$//" )
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

# Check 1 — Service exists
if kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" >/dev/null 2>&1; then
  add_check "service-exists" "true" "Service $SVC exists"
else
  add_check "service-exists" "false" "Service $SVC not found"
  printf '{"id":"svc-selector","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

# Check 2 — Selector matches expected value
actual_selector=$(kubectl --kubeconfig "$KUBECONFIG" get svc "$SVC" -n "$NS" \
  -o jsonpath='{.spec.selector.app}' 2>/dev/null || echo "")

if [ "$actual_selector" = "web-app" ]; then
  add_check "selector-correct" "true" "Selector is app=web-app"
else
  add_check "selector-correct" "false" "Selector is app=${actual_selector:-<missing>}, expected app=web-app"
fi

# Check 3 — Endpoints exist
ep_raw=$(kubectl --kubeconfig "$KUBECONFIG" get endpoints "$SVC" -n "$NS" \
  -o jsonpath='{.subsets[0].addresses[*].ip}' 2>/dev/null || true)
ep_count=0
if [ -n "$ep_raw" ]; then
  ep_count=$(printf '%s\n' $ep_raw | wc -w | tr -d ' ')
fi

if [ "${ep_count:-0}" -gt 0 ]; then
  add_check "has-endpoints" "true" "${ep_count} endpoint(s) found"
else
  add_check "has-endpoints" "false" "No endpoints — Service is not routing to any Pods"
fi

printf '{"id":"svc-selector","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
