#!/usr/bin/env bash
# Print the row count and the SHA256 of the ordered dump for one cluster.
# Usage: ./scripts/verify.sh kind-a
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/config.env"

CTX="${1:?usage: $0 <context>}"           # required argument, e.g. kind-a
NS="migrate-${STUDENT_ID}"
DB="deploy/db-${STUDENT_ID}"

# Run one SQL query in the DB Pod (timeout + retry; read-only queries are safe to repeat)
run_sql () {
  for attempt in 1 2 3; do
    if timeout 20 kubectl --context "$CTX" -n "$NS" exec "$DB" -- \
         sh -c "mysql -N -uroot -p\"\$MYSQL_ROOT_PASSWORD\" migrate -e \"$1\" 2>/dev/null"; then
      return 0
    fi
    echo "[verify] kubectl exec failed or timed out (attempt ${attempt}/3), retrying" >&2
    sleep 2
  done
  return 1
}

COUNT=$(run_sql "SELECT COUNT(*) FROM records")
SID_ROWS=$(run_sql "SELECT COUNT(*) FROM records WHERE payload LIKE '%${STUDENT_ID}%'")

# Same flags as manifests/jobs/dump-job.yaml, so the SHA256 matches the dump file
SHA=$(timeout 60 kubectl --context "$CTX" -n "$NS" exec "$DB" -- \
  sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --order-by-primary --skip-dump-date --skip-comments migrate 2>/dev/null' \
  | sha256sum | cut -d' ' -f1)

echo "context:              $CTX"
echo "rows:                 $COUNT"
echo "rows with student ID: $SID_ROWS"
echo "sha256:               $SHA"
