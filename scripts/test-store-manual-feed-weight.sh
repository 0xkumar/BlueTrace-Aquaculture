#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-manual-feed-weight-$$"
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
docker exec "$container" createdb -U postgres -T template0 packages
docker exec "$container" psql -U postgres -d packages -c "alter database packages set timezone='Asia/Kolkata'" >/dev/null
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d packages -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
run_sql supabase/migrations/202611240001_store_manual_feed_bag_weight.sql
run_sql supabase/tests/store_purchase_packages_smoke.sql
run_sql supabase/tests/store_liquid_purchase_units_smoke.sql
echo 'PASS Shared package fields: all four categories, kg/L, eight package types, exact costs, idempotency, corrections, legacy requests and permissions.'
run_sql supabase/tests/store_purchase_input_units_smoke.sql
run_sql supabase/tests/store_stock_history_smoke.sql
run_sql supabase/tests/store_entry_edits_smoke.sql
echo 'PASS Existing Store purchase input units, stock history, receipt edits and permissions.'

run_sql supabase/tests/store_manual_feed_bag_weight_smoke.sql
echo 'PASS Manual Feed bag weights: custom decimals, exact stock and cost, retries, corrections, precision and permissions.'
