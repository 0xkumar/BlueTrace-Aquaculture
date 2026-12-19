#!/usr/bin/env bash
# Isolated local PostGIS regression; no live credentials or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-nursery-integrity-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 nursery_integrity
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d nursery_integrity -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -60 "$log"; exit 1
 fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
repair=supabase/migrations/202612130001_nursery_transfer_integrity.sql
for migration in supabase/migrations/*.sql; do
 if [ "$migration" = "$repair" ]; then
  run_sql supabase/tests/nursery_integrity_upgrade_setup.sql
  echo 'PASS Legacy duplicate pond, missing feed and stale cost fixtures reproduce.'
 fi
 if [ "$migration" = "supabase/migrations/202612130002_nursery_calculation_consistency.sql" ]; then
  run_sql supabase/tests/nursery_calculation_upgrade_setup.sql
 fi
 run_sql "$migration"
done
echo 'PASS All migrations apply in an isolated database.'
run_sql supabase/tests/nursery_calculation_upgrade_check.sql
echo 'PASS Calculation upgrade preserves closed crop records, FIFO quantities, receipts and costs.'
run_sql supabase/tests/nursery_integrity_upgrade_check.sql
echo 'PASS Upgrade repairs legacy feed and costs while preserving saved pond identities.'
run_sql "$repair"
run_sql supabase/migrations/202612130002_nursery_calculation_consistency.sql
run_sql supabase/migrations/202612130002_nursery_calculation_consistency.sql
run_sql supabase/tests/nursery_integrity_upgrade_check.sql
run_sql supabase/tests/nursery_calculation_upgrade_check.sql
echo 'PASS Nursery repair and calculation migrations reapply safely.'
for test in nursery_calculation_consistency_smoke nursery_transfer_integrity_smoke manual_pond_measurements_smoke crop_groups_smoke nursery_post_transfer_usage_smoke pond_preparation_smoke farm_reset_smoke; do
 run_sql "supabase/tests/$test.sql"
 echo "PASS $test"
done
run_sql supabase/tests/nursery_expense_concurrency_setup.sql
edit_log=$(mktemp)
shift_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d nursery_integrity -v ON_ERROR_STOP=1 < supabase/tests/nursery_expense_concurrency_edit.sql > "$edit_log" 2>&1 &
edit_pid=$!
docker exec -i "$container" psql -U postgres -d nursery_integrity -v ON_ERROR_STOP=1 < supabase/tests/nursery_expense_concurrency_shift.sql > "$shift_log" 2>&1 &
shift_pid=$!
result=0
wait "$edit_pid" || result=1
wait "$shift_pid" || result=1
if [ "$result" != 0 ]; then cat "$edit_log" "$shift_log"; rm -f "$edit_log" "$shift_log"; exit 1; fi
rm -f "$edit_log" "$shift_log"
run_sql supabase/tests/nursery_expense_concurrency_check.sql
echo 'PASS Concurrent expense correction and downstream transfer retain corrected shares.'
