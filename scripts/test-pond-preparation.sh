#!/usr/bin/env bash
# Fresh, isolated PostgreSQL tests. No production connection or published port.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-preparation-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
if [ "$ready" != true ]; then echo 'Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 preparation_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d preparation_tests -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
# Manual SQL Editor updates can safely be reapplied.
run_sql supabase/migrations/202612050001_pond_preparation.sql
for test in pond_preparation_smoke daily_other_expenses_smoke daily_lab_report_controls_smoke optional_water_readings_smoke cycle_pond_edits_smoke farm_reset_smoke farm_reset_dependencies_smoke store_selection_categories_smoke store_lifecycle_smoke store_lifecycle_dependencies_smoke store_purchase_packages_smoke crop_groups_smoke; do
  run_sql "supabase/tests/$test.sql"
  echo "PASS $test"
done
echo 'PASS preparation and current-schema regressions on a fresh database; migration reapplied safely.'
