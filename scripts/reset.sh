#!/usr/bin/env sh
set -eu

endpoint="${SIMULATOR_URL:-http://127.0.0.1:30080}"

curl -fsS -X POST "${endpoint}/api/reset"
