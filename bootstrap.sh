#!/usr/bin/env bash
# Bootstrap: from a clean host (docker, kind, kubectl only) to a seeded cluster a
# with a serving app. Optionally also creates the empty cluster b.
# Usage: ./bootstrap.sh [studentID] [--with-b]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# --- Student ID: an argument overrides config.env, and config.env is updated
# --- so every other script uses the same single ID.
source config.env
WITH_B="no"
for arg in "$@"; do
  if [ "$arg" = "--with-b" ]; then
    WITH_B="yes"
  else
    STUDENT_ID="$arg"
  fi
done
echo "STUDENT_ID=${STUDENT_ID}" > config.env

NS="migrate-${STUDENT_ID}"
HOSTDIR="/tmp/migrate-${STUDENT_ID}"

# --- Log everything (with elapsed time) to evidence/ as proof of the 15-minute limit
mkdir -p evidence
LOG="evidence/bootstrap-$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee -a "$LOG") 2>&1
START=$SECONDS
step () { echo "[bootstrap +$((SECONDS - START))s] $*"; }

step "student ID ${STUDENT_ID}, with cluster b: ${WITH_B}"

step "checking tools"
for tool in docker kind kubectl; do
  command -v "$tool" >/dev/null || { echo "missing tool: $tool"; exit 1; }
done
docker info >/dev/null
if [ "$(cat /proc/sys/fs/inotify/max_user_instances)" -lt 512 ]; then
  echo "WARNING: fs.inotify.max_user_instances < 512; two kind clusters on one host may fail"
fi

step "rendering manifests"
./scripts/render.sh "$STUDENT_ID"

step "preparing shared host folder ${HOSTDIR}"
mkdir -p "$HOSTDIR"
chmod 777 "$HOSTDIR"

create_cluster () {   # $1 = a or b
  if kind get clusters | grep -qx "$1"; then
    step "cluster $1 already exists, skipping create"
  else
    step "creating kind cluster $1"
    kind create cluster --name "$1" --config "kind/cluster-$1.yaml"
  fi
}

deploy () {           # $1 = a or b
  local ctx="kind-$1"
  step "deploying manifests/$1 to ${ctx}"
  kubectl --context "$ctx" apply -f "manifests/$1/00-namespace.yaml"
  ./scripts/create-secret.sh "$ctx"
  kubectl --context "$ctx" apply -f "manifests/$1/"
  step "waiting for MySQL on ${ctx} (first start runs the init SQL)"
  kubectl --context "$ctx" -n "$NS" rollout status "deploy/db-${STUDENT_ID}" --timeout=600s
  step "waiting for the app on ${ctx}"
  kubectl --context "$ctx" -n "$NS" rollout status "deploy/app-${STUDENT_ID}" --timeout=300s
}

create_cluster a
deploy a

if [ "$WITH_B" = "yes" ]; then
  create_cluster b
  deploy b
fi

step "verifying seeding and the app on cluster a"
./scripts/verify.sh kind-a
for i in $(seq 1 15); do
  if curl -sf -m 2 http://localhost:30080/; then
    break
  fi
  sleep 1
done

step "done in $((SECONDS - START)) seconds (log: ${LOG})"
