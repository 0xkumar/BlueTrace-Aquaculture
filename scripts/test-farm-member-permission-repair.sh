#!/usr/bin/env bash
# Isolated local database only; no live credentials or network access.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-permission-repair-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --network none --name "$container" \
 -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 45); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL local Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 permission_repair
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d permission_repair -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
  echo "FAIL $1"; tail -60 "$log"; exit 1
 fi
}
repair=supabase/migrations/202612150001_restore_farm_member_permissions.sql
for sql in supabase/tests/local_postgres_bootstrap.sql supabase/migrations/*.sql; do
 if [ "$sql" != "$repair" ]; then run_sql "$sql"; fi
done
echo 'PASS existing migrations apply in isolation.'
run_sql supabase/tests/farm_member_permission_repair_setup.sql
run_sql "$repair"
run_sql supabase/tests/farm_member_permission_repair_check.sql
echo 'PASS missing column repaired; permissions, pond scope, policies, functions and queries verified.'
run_sql "$repair"
if ! docker exec "$container" psql -U postgres -d permission_repair -v ON_ERROR_STOP=1 -c \
 "select permission_repair_test.assert((select default_permission_level='READ' from public.farm_members where id='bf300000-0000-0000-0000-000000000002'),'later permission change preserved on reapplication')" > "$log" 2>&1; then
 cat "$log"; exit 1
fi
echo 'PASS reapplication preserves later permission changes.'
