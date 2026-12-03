#!/usr/bin/env bash
# Downtime probe: one request per second, each line timestamped in evidence/probe.log.
# The URL can be switched while running (unfreeze-b.sh rewrites the target file).
# Usage: ./scripts/probe.sh http://localhost:30080/      (stop with Ctrl+C)
set -uo pipefail                  # no -e: failed requests are expected during downtime

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/config.env"

URL="${1:?usage: $0 <url>}"
LOG="$ROOT/evidence/probe.log"
TARGET_FILE="/tmp/probe-target-${STUDENT_ID}"

echo "$URL" > "$TARGET_FILE"
echo "# probe started $(date -u +%FT%TZ) target=${URL}" | tee -a "$LOG"

while true; do
  TARGET="$(cat "$TARGET_FILE")"
  TS="$(date -u +%FT%TZ)"
  if BODY="$(curl -sf -m 1 "$TARGET")"; then
    echo "${TS} OK   ${TARGET} $(echo "$BODY" | grep -o 'records: [0-9]*')"
  else
    echo "${TS} FAIL ${TARGET}"
  fi | tee -a "$LOG"
  sleep 1
done
