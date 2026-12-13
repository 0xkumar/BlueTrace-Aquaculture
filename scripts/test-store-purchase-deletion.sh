#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-purchase-deletion-$$"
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
docker exec "$container" createdb -U postgres -T template0 purchase_deletion
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d purchase_deletion -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  if [[ "$migration" == *202611260001_delete_unused_store_purchases.sql ]]; then continue; fi
  run_sql "$migration"
done
run_sql supabase/tests/store_purchase_deletion_upgrade_setup.sql
run_sql supabase/migrations/202611260001_delete_unused_store_purchases.sql
run_sql supabase/tests/store_purchase_deletion_upgrade_check.sql
run_sql supabase/migrations/202611260001_delete_unused_store_purchases.sql
echo 'PASS Purchase deletion migration: existing used stock and PL protected; unused later PL retained; populated migration rerun succeeds.' 
run_sql supabase/tests/store_purchase_deletion_smoke.sql
echo 'PASS Purchase deletion: unused receipts, used receipt rejection, individual lots, permanent use lock, snapshots, stock value, PL, permissions, revision checks, audit and retry tombstones.'
run_sql supabase/tests/store_entry_edits_smoke.sql
run_sql supabase/tests/store_purchase_packages_smoke.sql
run_sql supabase/tests/store_pl_balance_value_smoke.sql
echo 'PASS Existing Store corrections, package purchases and PL valuation regressions.'
run_sql supabase/tests/store_purchase_deletion_concurrency_setup.sql
python3 scripts/test-store-purchase-deletion-concurrency.py "$container"
