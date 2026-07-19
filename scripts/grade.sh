#!/usr/bin/env sh
set -eu

endpoint="${SIMULATOR_URL:-http://127.0.0.1:30080}"

echo "Grading the exam simulator..."
response=$(curl -fsS -X POST "${endpoint}/api/grade")

GRADE_JSON="$response" python3 <<'PY'
import json, os

data = json.loads(os.environ["GRADE_JSON"])

print()
print("========================================")
print("             EXAM GRADE REPORT          ")
print("========================================")
print(f"Overall Score: {data.get('score', 0)} / {data.get('max', 0)} ({data.get('percentage', 0)}%)")
print("----------------------------------------")

for lab in data.get("labs") or []:
    status = f"{lab.get('score', 0)}/{lab.get('max', 0)}" if lab.get("ok") else "ERROR"
    cert = str(lab.get("cert", "?")).upper()
    title = lab.get("title") or lab.get("id") or "?"
    print(f"[{cert}] {title}: {status}")
    if lab.get("checks"):
        for check in lab["checks"]:
            mark = "✓" if check.get("pass") else "✗"
            print(f"  {mark} {check.get('name')}: {check.get('detail')}")
    elif lab.get("error"):
        print(f"  ✗ Error: {lab['error']}")

print("========================================")
print()
PY
