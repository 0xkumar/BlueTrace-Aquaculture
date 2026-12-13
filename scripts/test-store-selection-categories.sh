#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container=bluetrace-store-selection-test
log=$(mktemp)
bootstrap=$(mktemp)
trap 'rm -f "$log" "$bootstrap"' EXIT
if ! docker inspect "$container" >/dev/null 2>&1; then
  docker run -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
fi
docker start "$container" >/dev/null
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
database=store_selection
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
run_sql supabase/migrations/202612020001_store_product_selection_and_categories.sql
echo 'PASS All migrations apply; Store selection migration is repeatable.'
for test in store_selection_categories_smoke store_lifecycle_smoke store_lifecycle_dependencies_smoke store_activity_details_smoke farm_reset_smoke; do
  if [ -f "supabase/tests/$test.sql" ]; then
    run_sql "supabase/tests/$test.sql"
    echo "PASS $test"
  fi
done
