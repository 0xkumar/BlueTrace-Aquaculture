#!/usr/bin/env bash
# Disposable local database only; no live credentials or network access.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-pond-activity-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --network none --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 45); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL local Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 pond_activity
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d pond_activity -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -70 "$log"; exit 1
 fi
}
for sql in supabase/tests/local_postgres_bootstrap.sql supabase/migrations/*.sql; do run_sql "$sql"; done
echo 'PASS current database migrations apply locally.'
for test in pond_activity_smoke pond_insights_financial_details_smoke nursery_calculation_consistency_smoke pond_preparation_smoke create_pond_optional_location_smoke; do
 run_sql "supabase/tests/$test.sql"
 echo "PASS $test"
done

run_sql supabase/migrations/202612150004_pond_activity.sql
echo "PASS Pond Activity migration can be applied again without importing legacy logs."
