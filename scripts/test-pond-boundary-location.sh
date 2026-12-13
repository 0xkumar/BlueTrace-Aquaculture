#!/usr/bin/env bash
# Isolated local database; no production credentials or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-pond-boundary-$$"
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
docker exec "$container" createdb -U postgres -T template0 pin_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d pin_tests -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
run_sql supabase/migrations/202612060001_pond_location_pin.sql
run_sql supabase/migrations/202612060002_pond_boundary_location.sql
for test in pond_boundary_location_smoke pond_location_pin_smoke manual_pond_measurements_smoke cycle_pond_edits_smoke pond_preparation_smoke farm_reset_smoke farm_reset_dependencies_smoke; do
  run_sql "supabase/tests/$test.sql"
  echo "PASS $test"
done
echo 'PASS pond boundary location and current-schema regressions; migration reapplied safely.'
