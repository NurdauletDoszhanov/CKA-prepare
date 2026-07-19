#!/usr/bin/env sh
set -eu

endpoint="${SIMULATOR_URL:-http://127.0.0.1:30080}"
timeout="${SMOKE_TIMEOUT:-300}"
interval=5
elapsed=0

fail() {
  echo "smoke-test: $*" >&2
  exit 1
}

echo "smoke-test: waiting for ${endpoint}/api/health (timeout ${timeout}s)..."
while [ "$elapsed" -lt "$timeout" ]; do
  if curl -fsS "${endpoint}/api/health" >/dev/null 2>&1; then
    break
  fi
  sleep "$interval"
  elapsed=$((elapsed + interval))
done

[ "$elapsed" -lt "$timeout" ] || fail "app health endpoint did not become ready"

echo "smoke-test: waiting for cluster ready..."
elapsed=0
while [ "$elapsed" -lt "$timeout" ]; do
  state=$(curl -fsS "${endpoint}/api/status" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("cluster",{}).get("state",""))')
  if [ "$state" = "ready" ]; then
    break
  fi
  sleep "$interval"
  elapsed=$((elapsed + interval))
done

[ "$state" = "ready" ] || fail "cluster did not reach ready state (last: ${state:-unknown})"

echo "smoke-test: listing labs..."
lab_count=$(curl -fsS "${endpoint}/api/labs" | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("labs") or []))')
[ "${lab_count:-0}" -ge 9 ] || fail "expected at least 9 labs, found ${lab_count:-0}"

echo "smoke-test: seeding cka/svc-selector..."
curl -fsS -X POST "${endpoint}/api/labs/cka/svc-selector/setup" >/dev/null \
  || fail "svc-selector setup failed"

echo "smoke-test: verifying cka/svc-selector (expect partial score before fix)..."
verify_json=$(curl -fsS -X POST "${endpoint}/api/labs/cka/svc-selector/verify")
printf '%s' "$verify_json" | python3 -c '
import json, sys
data = json.load(sys.stdin)
if not data.get("ok"):
    raise SystemExit(data.get("error") or "verify request failed")
grade = data.get("grade") or {}
if "score" not in grade or "max" not in grade:
    raise SystemExit("verify response missing grade score/max")
print(f"  verify score: {grade[\"score\"]}/{grade[\"max\"]}")
'

echo "smoke-test: running overall grade report..."
./scripts/grade.sh >/dev/null || fail "grade.sh failed"

echo "smoke-test: all checks passed (${lab_count} labs, cluster ready)"
