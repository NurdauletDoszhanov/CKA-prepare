#!/usr/bin/env sh
set -eu

exec ttyd \
  --writable \
  --port "${TTYD_PORT:-7681}" \
  --interface 0.0.0.0 \
  --base-path "${TTYD_BASE_PATH:-/terminal/}" \
  --terminal-type xterm-256color \
  -t disableLeaveAlert=true \
  /usr/local/bin/terminal-session
