#!/usr/bin/env bash
# Store correction tests use an isolated local PostGIS database.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-store-edit-tests-$$"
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
docker exec "$container" createdb -U postgres -T template0 store_edits
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d store_edits -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
  echo "PASS $1"
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  # Exercise the documented upgrade from the last pre-cycle-edit schema.
  if [[ "$migration" == *20261031*.sql || "$migration" == *20261101*.sql ]]; then continue; fi
  run_sql "$migration"
done
run_sql release/BlueTrace-1.6.52-store-edits-database-update.sql
run_sql release/BlueTrace-1.6.52-store-edits-database-update.sql
run_sql supabase/migrations/202611010001_store_entry_edits.sql
run_sql supabase/tests/store_entry_edits_smoke.sql
run_sql supabase/tests/store_repricing_nursery_smoke.sql
run_sql supabase/tests/store_repricing_identity_smoke.sql
run_sql supabase/tests/store_repricing_pl_cycles_smoke.sql
run_sql supabase/tests/store_entry_edits_concurrency_setup.sql
for race in feed removal revision pl; do
  first_log=$(mktemp)
  second_log=$(mktemp)
  case "$race" in
    feed) first=edit_feed; second=feed ;;
    removal) first=edit_removal; second=remove ;;
    revision) first=revision_one; second=revision_two ;;
    pl) first=edit_pl; second=remove_pl ;;
  esac
  docker exec -i "$container" psql -U postgres -d store_edits -v ON_ERROR_STOP=1 < "supabase/tests/store_entry_edits_concurrency_$first.sql" > "$first_log" 2>&1 &
  first_pid=$!
  docker exec -i "$container" psql -U postgres -d store_edits -v ON_ERROR_STOP=1 < "supabase/tests/store_entry_edits_concurrency_$second.sql" > "$second_log" 2>&1 &
  second_pid=$!
  first_status=0; second_status=0
  wait "$first_pid" || first_status=$?
  wait "$second_pid" || second_status=$?
  if [[ "$first_status" -eq "$second_status" ]] || ! rg -qi 'required because|Not enough .*stock|Only .* available|entry changed|exceed.*PL already' "$first_log" "$second_log"; then
    echo "FAIL Store edit $race concurrency"
    cat "$first_log" "$second_log"
    rm -f "$first_log" "$second_log"
    exit 1
  fi
  rm -f "$first_log" "$second_log"
  echo "PASS Store edit $race concurrency"
done
run_sql supabase/tests/store_entry_edits_concurrency_check.sql
