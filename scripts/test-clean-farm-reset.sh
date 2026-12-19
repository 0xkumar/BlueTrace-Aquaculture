#!/usr/bin/env bash
# Disposable PostGIS tests only. No live credentials, network, or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-clean-farm-reset-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --network none --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 90); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 clean_reset
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d clean_reset -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -70 "$log"; exit 1
 fi
}
for sql in supabase/tests/local_postgres_bootstrap.sql supabase/migrations/*.sql; do
 if [[ "$sql" == *202612140001_clean_farm_reset.sql ]]; then
  run_sql supabase/tests/clean_farm_reset_upgrade_setup.sql
 fi
 if [[ "$sql" == *202612140002_multiple_farms.sql ]]; then
  run_sql supabase/tests/multiple_farms_upgrade_setup.sql
 fi
 if [[ "$sql" == *202612150004_pond_activity.sql ]]; then
  # Historical duplicate-name fixtures belong before identity protection.
  # The committed-data suite below verifies reset on the final schema.
  run_sql supabase/tests/farm_reset_smoke.sql
  echo 'PASS Historical reset and duplicate-name fixture.'
 fi
 run_sql "$sql"
done
echo 'PASS All migrations apply in isolation.'
run_sql supabase/tests/multiple_farms_upgrade_check.sql
echo 'PASS Legacy blocks split by farm without losing assignments.'
run_sql supabase/migrations/202612140002_multiple_farms.sql
echo 'PASS Multiple-farm migration reapplies safely.'
run_sql supabase/tests/clean_farm_reset_upgrade_check.sql
echo 'PASS Existing test-build Store definitions and deleted report snapshots are cleaned.'
run_sql supabase/migrations/202612140001_clean_farm_reset.sql
echo 'PASS Clean reset migration reapplies safely.'
# Replaying an old function definition must not remove the forward repair from
# the final-schema tests. Its preflight explicitly accepts this mixed state.
run_sql supabase/migrations/202612180001_pond_activity_farm_reset.sql
run_sql supabase/migrations/202612180001_pond_activity_farm_reset.sql
echo 'PASS Current Pond Activity reset repair reapplies safely.'
for test in multiple_farms_smoke clean_farm_reset_smoke committed_pond_activity_reset_smoke pond_preparation_smoke nursery_transfer_integrity_smoke; do
 run_sql "supabase/tests/$test.sql"
 echo "PASS $test"
done
run_sql supabase/tests/clean_farm_reset_concurrency_setup.sql
save_log=$(mktemp)
reset_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d clean_reset -v ON_ERROR_STOP=1 < supabase/tests/clean_farm_reset_concurrency_save.sql > "$save_log" 2>&1 &
save_pid=$!
locked=false
for attempt in $(seq 1 40); do
 if docker exec "$container" psql -U postgres -d clean_reset -Atc "select 1 from pg_locks where locktype='advisory' and classid=845321 and objid=1" | rg -q 1; then locked=true; break; fi
 sleep 0.05
done
if [ "$locked" != true ]; then cat "$save_log"; rm -f "$save_log" "$reset_log"; echo 'FAIL Save race did not acquire its pond lock'; exit 1; fi
docker exec -i "$container" psql -U postgres -d clean_reset -v ON_ERROR_STOP=1 < supabase/tests/clean_farm_reset_concurrency_reset.sql > "$reset_log" 2>&1 &
reset_pid=$!
result=0
wait "$save_pid" || result=1
wait "$reset_pid" || result=1
if [ "$result" != 0 ]; then cat "$save_log" "$reset_log"; rm -f "$save_log" "$reset_log"; exit 1; fi
rm -f "$save_log" "$reset_log"
run_sql supabase/tests/clean_farm_reset_concurrency_check.sql
echo 'PASS Concurrent report save and farm reset complete without deadlock or leftover records.'
