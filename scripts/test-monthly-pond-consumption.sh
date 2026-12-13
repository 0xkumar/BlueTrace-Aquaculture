#!/usr/bin/env bash
# Isolated reporting regression. No host ports or production credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-monthly-test-$$"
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
docker exec "$container" createdb -U postgres -T template0 monthly
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d monthly -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -45 "$log"; exit 1
 fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for previous in supabase/migrations/*.sql; do run_sql "$previous"; done
echo 'PASS All migrations apply in a fresh isolated database.'
run_sql supabase/migrations/202612120002_monthly_pond_consumption.sql
echo 'PASS Monthly migration reapplies safely.'
for test in monthly_pond_consumption_smoke nursery_post_transfer_usage_smoke pond_preparation_smoke daily_other_expenses_smoke store_lifecycle_smoke store_lifecycle_dependencies_smoke farm_reset_smoke farm_reset_dependencies_smoke; do
 run_sql "supabase/tests/$test.sql"
 echo "PASS $test"
done
