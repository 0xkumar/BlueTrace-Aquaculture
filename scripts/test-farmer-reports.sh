#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-reports-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 90); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
if [ "$ready" != true ]; then docker logs "$container"; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 farmer_reports
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d farmer_reports -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; tail -70 "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
run_sql supabase/migrations/202611150001_farmer_reports.sql
for suite in farmer_reports_smoke crop_groups_smoke store_pl_available_purchases_smoke pond_organization_smoke; do
  run_sql "supabase/tests/$suite.sql"
  echo "PASS $suite"
done
