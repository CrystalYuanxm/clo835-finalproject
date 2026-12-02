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
Job cannot be modified, so we need to delete the old one before restart.dump file in the /tmp/migrate-135959252/dump.sql of the EC2
    kubectl --context kind-a -n migrate-135959252 delete job dump-135959252 --ignore-not-found
    kubectl --context kind-a apply -f manifests/jobs/dump-job.yaml
    kubectl --context kind-a -n migrate-135959252 wait --for=condition=complete job/dump-135959252 --timeout=120s
    kubectl --context kind-a -n migrate-135959252 logs job/dump-135959252
    ls -l /tmp/migrate-135959252/dump.sql

## 5. Compute and record the checksum


## 6. Restore on cluster b and verify
The rows number of b is the same as a

## 7. Cut over and measure downtime
TODO

## 8. Roll back if the restore fails
TODO
