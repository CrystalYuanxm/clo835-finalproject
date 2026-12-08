# Runbook - CLO835 Project 6: Two-cluster data migration

All commands run from the repo root on the EC2 host.

## 1. Bootstrap cluster a and verify seeding

Bootstrap from a clean host (Docker, kind and kubectl only). The script renders the manifests, creates cluster a (and cluster b with --with-b), deploys everything and verifies the seed data. Expected: under 15 minutes; the full log with elapsed time is saved in evidence/.

    ./bootstrap.sh 135959252 --with-b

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

freeze.sh scales the app on cluster a to 0 replicas and sets MySQL to super_read_only, so nobody can write anymore, including root and scripts that connect to the database directly. Expected: the deployment shows 0/0 and the script ends with "OK: no writers remain".

    ./scripts/freeze.sh
    kubectl --context kind-a -n migrate-135959252 get deploy app-135959252

Optional proof that the freeze works: an insert as root is rejected with ERROR 1290.

    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "INSERT INTO records (payload) VALUES (\"should-fail\")"'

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

Check the instructor's marker rows on b (replace MARKER with the string the instructor gives):

    kubectl --context kind-b -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "SELECT * FROM records WHERE payload LIKE \"%MARKER%\";"'

## 7. Cut over and measure downtime

probe.sh sends one request per second and logs a timestamped OK or FAIL line. Start it in a second terminal before the freeze:

    ./scripts/probe.sh http://localhost:30080/

After the restore and `./scripts/verify.sh kind-b` match cluster a, switch traffic to b. unfreeze-b.sh first checks that the app on b serves the page, then points the probe at b (port 30081):

    ./scripts/unfreeze-b.sh

Stop the probe with Ctrl+C and read the downtime. Downtime = time from the first FAIL to the last FAIL, and it must be under 10 minutes.

    grep FAIL evidence/probe.log | sed -n '1p;$p'
    grep -c FAIL evidence/probe.log

## 8. Roll back if the restore fails

If the restore fails or the checksums of a and b do not match, do not run unfreeze-b.sh and abandon the cutover. unfreeze-a.sh turns off read-only mode on cluster a and scales the app back to 2 replicas. The probe still points at a, so it shows OK again. Expected: the page shows the original row count.

    ./scripts/unfreeze-a.sh
    curl http://localhost:30080/

## 9. Break and repair: delete the MySQL Pod on cluster a

Do this before the migration starts. First record the row count and a data-only checksum (--no-create-info dumps only the rows, not the CREATE TABLE line).

    ./scripts/verify.sh kind-a
    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --no-create-info --single-transaction --order-by-primary --skip-dump-date --skip-comments migrate 2>/dev/null' | sha256sum
    kubectl --context kind-a -n migrate-135959252 get pods -o wide

Break: delete the MySQL Pod. Expected: the Deployment creates a new Pod; while MySQL is down, /healthz returns 503 and the app Pods become 0/1 (NotReady), so the Service stops sending them traffic.

    kubectl --context kind-a -n migrate-135959252 delete pod -l app=db-135959252
    kubectl --context kind-a -n migrate-135959252 get pods
    curl -s -o /dev/null -w "%{http_code}\n" http://localhost:30080/healthz

Diagnose: look at the Pod status and the events of the new MySQL Pod.

    kubectl --context kind-a -n migrate-135959252 describe pod -l app=db-135959252 | tail -15

Repair and verify: wait for MySQL and the app to be ready again. Expected: the new Pod reuses the PVC db-data-135959252, so the row count and the data-only checksum are the same as before. The full SHA256 from verify.sh can change, because a restart recalculates AUTO_INCREMENT in the CREATE TABLE line; the rows themselves do not change.

    kubectl --context kind-a -n migrate-135959252 rollout status deploy/db-135959252 --timeout=180s
    kubectl --context kind-a -n migrate-135959252 rollout status deploy/app-135959252 --timeout=120s
    curl http://localhost:30080/
    ./scripts/verify.sh kind-a
    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --no-create-info --single-transaction --order-by-primary --skip-dump-date --skip-comments migrate 2>/dev/null' | sha256sum
