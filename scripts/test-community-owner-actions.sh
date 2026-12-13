#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-community-owner-$$"
log=$(mktemp)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -f "$log"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
docker exec "$container" createdb -U postgres -T template0 owner_actions
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d owner_actions -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  if [[ "$migration" == *202611250001_community_owner_actions.sql ]]; then
    run_sql supabase/tests/community_owner_upgrade_setup.sql
  fi
  run_sql "$migration"
done
run_sql supabase/migrations/202611250001_community_owner_actions.sql
run_sql supabase/tests/community_owner_actions_smoke.sql
cat "$log"
run_sql supabase/tests/community_qa_smoke.sql
cat "$log"
run_sql supabase/tests/community_owner_concurrency_setup.sql
python3 scripts/test-community-owner-concurrency.py "$container"
