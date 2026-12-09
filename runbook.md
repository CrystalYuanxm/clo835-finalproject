# Runbook - CLO835 Project 6: Two-cluster data migration

All commands run from the repo root on the EC2 host. The sections follow the order of the live demo.
Student ID: 135959252 (set in config.env). Use two terminals: terminal 1 for commands, terminal 2 for the probe.

## 0. Before the demo: bootstrap from a clean host

Bootstrap renders the manifests, creates cluster a and cluster b (--with-b), deploys everything and verifies the seed data. Expected: under 15 minutes; the log with elapsed time is saved in evidence/. To start from scratch, delete the old clusters first.

    kind delete cluster --name a
    kind delete cluster --name b
    sudo rm -rf /tmp/migrate-135959252
    ./bootstrap.sh 135959252 --with-b

Check that everything is ready. Expected: cluster a has 500 rows, cluster b has 0 rows, git is clean.

    ./scripts/verify.sh kind-a
    ./scripts/verify.sh kind-b
    git status
    git log -1

## 1. Show the cluster and verify the seed data on cluster a

Each kind cluster has one node, the control-plane node, and it runs all the Pods (see the NODE column). Expected: 500 rows, and every seed row contains the student ID; the page shows the student ID and the row count.

    git log -1
    kubectl --context kind-a get nodes
    kubectl --context kind-a -n migrate-135959252 get pods -o wide
    ./scripts/verify.sh kind-a
    curl http://localhost:30080/

## 2. Break and repair: delete the MySQL Pod on cluster a

Before the break, record a data-only checksum (--no-create-info dumps only the rows, not the CREATE TABLE line).

    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --no-create-info --single-transaction --order-by-primary --skip-dump-date --skip-comments migrate 2>/dev/null' | sha256sum

Break: delete the MySQL Pod. Expected: the Deployment creates a new Pod. While MySQL is down, /healthz returns 503 and the app Pods become 0/1 (not ready), so the Service stops sending them traffic.

    kubectl --context kind-a -n migrate-135959252 delete pod -l app=db-135959252
    kubectl --context kind-a -n migrate-135959252 get pods
    curl -s -o /dev/null -w "%{http_code}\n" http://localhost:30080/healthz

Diagnose: check the events of the new MySQL Pod.

    kubectl --context kind-a -n migrate-135959252 describe pod -l app=db-135959252 | tail -15

Repair and verify: wait until MySQL and the app are ready again. Expected: the new Pod uses the same PVC db-data-135959252, so the data-only checksum is the same as before. (The full SHA256 from verify.sh can change after a restart, because MySQL recalculates AUTO_INCREMENT in the CREATE TABLE line. The rows do not change.)

    kubectl --context kind-a -n migrate-135959252 rollout status deploy/db-135959252 --timeout=180s
    kubectl --context kind-a -n migrate-135959252 rollout status deploy/app-135959252 --timeout=120s
    curl http://localhost:30080/
    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --no-create-info --single-transaction --order-by-primary --skip-dump-date --skip-comments migrate 2>/dev/null' | sha256sum

## 3. Instructor inserts marker rows, then start the probe

Do this after section 2 and before the freeze in section 5: after the freeze, MySQL is read-only and every insert is rejected.

In the demo, the instructor runs the insert script against cluster a and gives the marker string (MARKER in section 7). Write it down.

For a rehearsal, simulate the instructor with 6 marker rows (TWIST-PRACTICE-1 to 6):

    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "INSERT INTO records (payload) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n<6) SELECT CONCAT(\"TWIST-PRACTICE-\", n) FROM s;" 2>/dev/null'

In terminal 2, start the probe. It sends one request per second and writes a timestamped OK or FAIL line to evidence/probe.log. Expected: one OK line per second.

    ./scripts/probe.sh http://localhost:30080/

## 4. Show that cluster b is empty

Cluster b was created by bootstrap.sh. Expected: 0 rows, and the page on port 30081 shows records: 0.

    kubectl --context kind-b -n migrate-135959252 get pods
    ./scripts/verify.sh kind-b
    curl http://localhost:30081/

If cluster b does not exist, create it. Order matters: the namespace first, then the Secret (MySQL and the app read their passwords from it), then the whole folder.

    kind create cluster --name b --config kind/cluster-b.yaml
    kubectl --context kind-b apply -f manifests/b/00-namespace.yaml
    ./scripts/create-secret.sh kind-b
    kubectl --context kind-b apply -f manifests/b/

## 5. Freeze writes on cluster a

freeze.sh scales the app on cluster a to 0 and sets MySQL to super_read_only, so nobody can write, including root and scripts that connect to MySQL directly. Expected: the deployment shows 0/0, the script ends with "OK: no writers remain", and the probe starts to show FAIL.

    ./scripts/freeze.sh
    kubectl --context kind-a -n migrate-135959252 get deploy app-135959252

Optional proof: an insert as root is rejected with ERROR 1290.

    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "INSERT INTO records (payload) VALUES (\"should-fail\")"'

## 6. Run the dump Job and compute the checksum

A completed Job cannot be re-run, so delete the old one first (--ignore-not-found avoids an error on the first run). The dump Job writes an ordered dump to /tmp/migrate-135959252/dump.sql on the EC2 host. Expected: the SHA256 of the dump file and the SHA256 from verify.sh on a are the same, and the row count includes the instructor's marker rows.

    kubectl --context kind-a -n migrate-135959252 delete job dump-135959252 --ignore-not-found
    kubectl --context kind-a apply -f manifests/jobs/dump-job.yaml
    kubectl --context kind-a -n migrate-135959252 wait --for=condition=complete job/dump-135959252 --timeout=120s
    ls -l /tmp/migrate-135959252/dump.sql
    sha256sum /tmp/migrate-135959252/dump.sql
    ./scripts/verify.sh kind-a

## 7. Restore on cluster b and verify

The restore Job reads the same host folder (read-only) and loads the dump into cluster b. Expected: the row count and the SHA256 on b are exactly the same as on a.

    kubectl --context kind-b -n migrate-135959252 delete job restore-135959252 --ignore-not-found
    kubectl --context kind-b apply -f manifests/jobs/restore-job.yaml
    kubectl --context kind-b -n migrate-135959252 wait --for=condition=complete job/restore-135959252 --timeout=120s
    ./scripts/verify.sh kind-b

Query the instructor's marker rows on b (replace MARKER with the instructor's string). Expected: all of them are present.

    kubectl --context kind-b -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "SELECT * FROM records WHERE payload LIKE \"%MARKER%\";"'

## 8. Cut over to cluster b and measure the downtime

unfreeze-b.sh checks that the app on b serves the page, then points the probe at b (port 30081). Expected: the probe shows OK again on port 30081.

    ./scripts/unfreeze-b.sh

Stop the probe in terminal 2 with Ctrl+C. Downtime = time from the first FAIL to the last FAIL; it must be under 10 minutes.

    grep FAIL evidence/probe.log | sed -n '1p;$p'
    F=$(grep FAIL evidence/probe.log | head -1 | cut -d' ' -f1)
    L=$(grep FAIL evidence/probe.log | tail -1 | cut -d' ' -f1)
    echo "downtime: $(( $(date -d "$L" +%s) - $(date -d "$F" +%s) + 1 )) seconds"

Append the final row to ledger.md and compare it with the rehearsal rows.

    nano ledger.md

## 9. Roll back if the restore fails

If the restore fails or the SHA256 on a and b do not match, do not run unfreeze-b.sh and abandon the cutover. unfreeze-a.sh turns off read-only mode on cluster a and scales the app back to 2 replicas. The probe still points at a, so it shows OK again. Expected: the page shows the original row count.

    ./scripts/unfreeze-a.sh
    curl http://localhost:30080/
