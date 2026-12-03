#!/usr/bin/env bash
# Rollback: undo the freeze on cluster a (writable DB, app back to 2 replicas).
# Usage: ./scripts/unfreeze-a.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/config.env"

CTX="kind-a"
NS="migrate-${STUDENT_ID}"
APP="app-${STUDENT_ID}"
DB="deploy/db-${STUDENT_ID}"

kubectl --context "$CTX" -n "$NS" exec "$DB" -- \
  sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SET GLOBAL super_read_only = OFF; SET GLOBAL read_only = OFF;" 2>/dev/null'
kubectl --context "$CTX" -n "$NS" scale deploy "$APP" --replicas=2
kubectl --context "$CTX" -n "$NS" rollout status deploy "$APP" --timeout=120s
echo "[unfreeze-a] cluster a is writable and serving again"
