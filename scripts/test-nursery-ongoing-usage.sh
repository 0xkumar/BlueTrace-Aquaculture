#!/usr/bin/env bash
# Local-only regression; no ports, production credentials, or live farm changes.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-nursery-usage-test-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 nursery_usage
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d nursery_usage -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -45 "$log"; exit 1
 fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
migration=supabase/migrations/202612120001_nursery_ongoing_store_usage.sql
for previous in supabase/migrations/*.sql; do
 if [ "$previous" = "$migration" ]; then break; fi
 run_sql "$previous"
done
echo 'PASS Existing migrations apply in an isolated database.'
if docker exec -i "$container" psql -U postgres -d nursery_usage -v ON_ERROR_STOP=1 < supabase/tests/nursery_post_transfer_usage_smoke.sql > "$log" 2>&1; then
 echo 'FAIL Regression did not reproduce before the fix'; exit 1
fi
if ! rg -q 'This usage belongs to a closed or nursery-transferred cycle and is protected' "$log"; then
 tail -45 "$log"; exit 1
fi
echo 'PASS Reproduced the exact reported error on a new destination feed entry.'
run_sql "$migration"
run_sql "$migration"
echo 'PASS Migration applies and reapplies safely.'
for test in nursery_post_transfer_usage_smoke store_lifecycle_smoke store_lifecycle_dependencies_smoke farm_reset_smoke farm_reset_dependencies_smoke; do
 run_sql "supabase/tests/$test.sql"
 echo "PASS $test"
done
for later in supabase/migrations/*.sql; do
 if [[ "$later" > "$migration" ]]; then run_sql "$later"; fi
done
run_sql supabase/tests/nursery_post_transfer_usage_smoke.sql
run_sql supabase/tests/nursery_transfer_integrity_smoke.sql
echo 'PASS Current schema retains ongoing usage and nursery integrity.'
