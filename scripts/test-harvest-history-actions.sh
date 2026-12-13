#!/usr/bin/env bash
# Local verification of the shared Daily Inputs / Pond History harvest backend.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-harvest-history-$$"
log=$(mktemp)
race_one=$(mktemp)
race_two=$(mktemp)
cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  rm -f "$log" "$race_one" "$race_two"
}
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
if [ "$ready" != true ]; then echo 'Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 harvest_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d harvest_tests -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
run_sql supabase/tests/harvest_observation_controls_smoke.sql
echo 'PASS Harvest backend: exact saved IDs/revisions, edit/delete, retries, financial totals, stock preservation, permission enforcement and deletion audit.'
run_sql supabase/tests/harvest_observation_concurrency_setup.sql
docker exec -i "$container" psql -U postgres -d harvest_tests -v ON_ERROR_STOP=1 < supabase/tests/harvest_observation_concurrency_one.sql > "$race_one" 2>&1 &
race_one_pid=$!
docker exec -i "$container" psql -U postgres -d harvest_tests -v ON_ERROR_STOP=1 < supabase/tests/harvest_observation_concurrency_two.sql > "$race_two" 2>&1 &
race_two_pid=$!
race_one_status=0
race_two_status=0
wait "$race_one_pid" || race_one_status=$?
wait "$race_two_pid" || race_two_status=$?
if [[ "$race_one_status" -eq "$race_two_status" ]] || ! rg -q 'Only one harvest per pond per day' "$race_one" "$race_two"; then
  cat "$race_one" "$race_two"
  exit 1
fi
run_sql supabase/tests/harvest_observation_concurrency_check.sql
echo 'PASS Harvest concurrency: a simultaneous save through two entry paths cannot duplicate a harvest or its revenue.'
