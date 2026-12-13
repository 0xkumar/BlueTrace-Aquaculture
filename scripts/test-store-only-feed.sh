#!/usr/bin/env bash
# Isolated local validation. No production credentials or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-store-only-feed-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
if [ "$ready" != true ]; then docker logs "$container"; echo 'Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 store_only_feed
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d store_only_feed -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  # This smoke test covers the feed-only upgrade before treatment becomes
  # Store-only. The treatment harness verifies the final combined schema.
  if [[ "$migration" == *202611090002_store_only_treatment_records.sql ]]; then continue; fi
  run_sql "$migration"
done
run_sql supabase/migrations/202611090001_store_only_feed_records.sql
run_sql supabase/tests/store_only_feed_records_smoke.sql
echo 'PASS Store-only feed migration and stock/revision smoke tests'
