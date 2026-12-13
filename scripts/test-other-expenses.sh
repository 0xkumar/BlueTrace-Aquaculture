#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-other-expenses-$$"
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
docker exec "$container" createdb -U postgres -T template0 expense_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d expense_tests -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
run_sql supabase/migrations/202611220001_daily_other_expenses.sql
run_sql supabase/tests/daily_other_expenses_smoke.sql
run_sql supabase/tests/crop_groups_smoke.sql
echo 'PASS Other Expenses: atomic saves, retries, editing, deletion, access, cycle isolation, history and economics; existing cycle setup regression.'
