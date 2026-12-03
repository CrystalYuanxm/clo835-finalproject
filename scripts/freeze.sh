#!/usr/bin/env bash
# Freeze writes on cluster a: scale the app to 0 and make MySQL super_read_only,
# then verify that no writers remain.
# Usage: ./scripts/freeze.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/config.env"

CTX="kind-a"
NS="migrate-${STUDENT_ID}"
APP="app-${STUDENT_ID}"
DB="deploy/db-${STUDENT_ID}"

run_sql () {
  kubectl --context "$CTX" -n "$NS" exec "$DB" -- \
    sh -c "mysql -N -uroot -p\"\$MYSQL_ROOT_PASSWORD\" migrate -e \"$1\" 2>/dev/null"
}

echo "[freeze] $(date -u +%FT%TZ) scaling ${APP} to 0 on ${CTX}"
kubectl --context "$CTX" -n "$NS" scale deploy "$APP" --replicas=0
# wait until the app Pods are really gone (|| true: no Pods left is fine)
kubectl --context "$CTX" -n "$NS" wait --for=delete pod -l app="$APP" --timeout=60s || true

# Block ALL writers, including root and scripts that bypass the app
echo "[freeze] setting MySQL super_read_only=ON"
run_sql "SET GLOBAL super_read_only = ON"

# Verify: 0 app replicas, no app DB connections, DB is read-only
kubectl --context "$CTX" -n "$NS" get deploy "$APP"
APP_CONN=$(run_sql "SELECT COUNT(*) FROM information_schema.processlist WHERE user='app'")
RO=$(run_sql "SELECT @@global.super_read_only")
echo "[freeze] app DB connections: ${APP_CONN}, super_read_only: ${RO}"

if [ "$APP_CONN" != "0" ] || [ "$RO" != "1" ]; then
  echo "[freeze] FAILED: writers may remain"
  exit 1
fi
echo "[freeze] OK: no writers remain"
