#!/usr/bin/env bash
# Cutover: make sure cluster b's app is up and serving data, then point the probe at it.
# Usage: ./scripts/unfreeze-b.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/config.env"

CTX="kind-b"
NS="migrate-${STUDENT_ID}"
APP="app-${STUDENT_ID}"
URL_B="http://localhost:30081/"
TARGET_FILE="/tmp/probe-target-${STUDENT_ID}"   # probe.sh reads its URL from here

kubectl --context "$CTX" -n "$NS" scale deploy "$APP" --replicas=2
kubectl --context "$CTX" -n "$NS" rollout status deploy "$APP" --timeout=120s

# Only switch if b really serves the page with the row count
if ! curl -sf -m 3 "$URL_B" | grep -q "records:"; then
  echo "[unfreeze-b] FAILED: ${URL_B} is not serving; traffic NOT switched"
  exit 1
fi

echo "$URL_B" > "$TARGET_FILE"
echo "[unfreeze-b] $(date -u +%FT%TZ) traffic now points at cluster b: ${URL_B}"
