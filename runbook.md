# Runbook - CLO835 Project 6: Two-cluster data migration

All commands run from the repo root on the EC2 host.

## 1. Bootstrap cluster a and verify seeding

TODO: bootstrap.sh (phase 6)

verify the seed data, to check if there are 500 rows

    kubectl --context kind-a -n migrate-135959252 get pods
    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "SELECT COUNT(*) FROM records; SELECT * FROM records LIMIT 3;"'

Verify the app

    curl http://localhost:30080/
    curl http://localhost:30080/healthz
## 2. Create and prepare cluster b

Order matters: first create the namespace, so that the other resources are placed in it. Then create the Secret, because MySQL and the app read their passwords from it. Then apply the entire folder. If the Secret does not exist, the MySQL and app Pods cannot start.

    kind create cluster --name b --config kind/cluster-b.yaml
    kubectl --context kind-b apply -f manifests/b/00-namespace.yaml
    ./scripts/create-secret.sh kind-b
    kubectl --context kind-b apply -f manifests/b/
    kubectl --context kind-b -n migrate-135959252 get pods

Verify that cluster b is empty. Expected: all Pods are 1/1 Running, the records table exists with 0 rows, and the web page also shows 0 rows.

    kubectl --context kind-b -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "SELECT COUNT(*) FROM records;"'
    curl http://localhost:30081/

## 3. Freeze writes on cluster a
TODO
## 4. Run the dump Job

A completed Job cannot be modified or re-run, so we delete the old one before running it again. `--ignore-not-found` avoids an error on the first run. The dump file is written to /tmp/migrate-135959252/dump.sql on the EC2 host.

    kubectl --context kind-a -n migrate-135959252 delete job dump-135959252 --ignore-not-found
    kubectl --context kind-a apply -f manifests/jobs/dump-job.yaml
    kubectl --context kind-a -n migrate-135959252 wait --for=condition=complete job/dump-135959252 --timeout=120s
    kubectl --context kind-a -n migrate-135959252 logs job/dump-135959252
    ls -l /tmp/migrate-135959252/dump.sql

## 5. Compute and record the checksum

Calculate the SHA256 of the dump file, then run verify.sh on both sides. Expected: all SHA256 values are the same, and the row counts of a and b are the same.

    sha256sum /tmp/migrate-135959252/dump.sql
    ./scripts/verify.sh kind-a
    ./scripts/verify.sh kind-b

## 6. Restore on cluster b and verify

Expected: the row count of b is the same as a.

    kubectl --context kind-b -n migrate-135959252 delete job restore-135959252 --ignore-not-found
    kubectl --context kind-b apply -f manifests/jobs/restore-job.yaml
    kubectl --context kind-b -n migrate-135959252 wait --for=condition=complete job/restore-135959252 --timeout=120s
    curl http://localhost:30081/
    ./scripts/verify.sh kind-b
## 7. Cut over and measure downtime
TODO

## 8. Roll back if the restore fails
TODO
