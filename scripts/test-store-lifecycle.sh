#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="${STORE_TEST_CONTAINER:-bluetrace-store-lifecycle-test}"
database="store_lifecycle"
log=$(mktemp)
bootstrap=$(mktemp)
trap 'rm -f "$log" "$bootstrap"' EXIT
docker exec "$container" dropdb -U postgres --if-exists "$database" >/dev/null
docker exec "$container" createdb -U postgres -T template0 "$database"
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d "$database" -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; cat "$log"; exit 1
 fi
}
if docker exec "$container" psql -U postgres -d postgres -Atc "select 1 from pg_roles where rolname='anon'" | rg -q 1; then
 sed '/^create role /d' supabase/tests/local_postgres_bootstrap.sql > "$bootstrap"
else
 cp supabase/tests/local_postgres_bootstrap.sql "$bootstrap"
fi
run_sql "$bootstrap"
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
echo 'PASS All migrations apply to an isolated database.'
for migration in supabase/migrations/20261127*.sql supabase/migrations/20261129*.sql; do run_sql "$migration"; done
echo 'PASS Store lifecycle migrations are repeatable.'
if [ -f supabase/tests/store_lifecycle_smoke.sql ]; then
 run_sql supabase/tests/store_lifecycle_smoke.sql
 echo 'PASS Store lifecycle invariants.'
fi

run_sql supabase/tests/store_lifecycle_dependencies_smoke.sql
echo 'PASS Nursery feed, treatment and PL dependencies remain protected.'

run_sql supabase/tests/farm_reset_smoke.sql
echo 'PASS Complete farm deletion, repeated historical ponds, retries, old archives and fresh onboarding.'

run_sql supabase/tests/farm_reset_dependencies_smoke.sql
echo 'PASS Full reset with nursery transfers, used stock, PL, harvests and counterparty transactions.'

run_sql supabase/tests/store_activity_smoke.sql
echo 'PASS Store activity history, actors, permissions, retries, backfill and pagination.'

run_sql supabase/tests/store_activity_details_smoke.sql
echo 'PASS Immutable purchase comparisons, PL, lifecycle details, backfill, immediate constraints and private prices.'
