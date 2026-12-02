## 1. Bootstrap cluster a and verify seeding

TODO: bootstrap.sh (phase 6)

verify the seed data, to check if there are 500 rows

    kubectl --context kind-a -n migrate-135959252 get pods
    kubectl --context kind-a -n migrate-135959252 exec deploy/db-135959252 -- \
      sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" migrate -e "SELECT COUNT(*) FROM records; SELECT * FROM records LIMIT 3;"'

Verify the app

    curl http://localhost:30080/
    curl http://localhost:30080/healthz
