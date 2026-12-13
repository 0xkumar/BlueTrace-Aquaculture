#!/usr/bin/env bash
# Runs only isolated local PostgreSQL; no host ports or production credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
container="bluetrace-dated-stock-tests-$$"
workdir=$(mktemp -d)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$workdir"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
 if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
 sleep 1
done
if [ "$ready" != true ]; then echo 'FAIL Local Postgres did not become ready'; exit 1; fi
database=dated_full
run_sql() {
 if ! docker exec -i "$container" psql -U postgres -d "$database" -v ON_ERROR_STOP=1 < "$1" > "$workdir/sql.log" 2>&1; then
  echo "FAIL $database: $1"; tail -65 "$workdir/sql.log"; exit 1
 fi
}
docker exec "$container" createdb -U postgres -T template0 "$database"
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do run_sql "$migration"; done
echo 'PASS All migrations apply to a fresh isolated PostgreSQL 16/PostGIS database.'
run_sql supabase/tests/store_purchase_usage_dates_smoke.sql
echo 'PASS Full chain: all categories, same-day/earlier dates, modern and legacy RPCs, FIFO costs, corrections, direct guards, timezone fallback, stock reconciliation.'
run_sql supabase/migrations/202612120003_store_purchase_usage_dates.sql
run_sql supabase/tests/store_purchase_usage_dates_smoke.sql
echo 'PASS Purchase-date migration reapplies safely and all dated-stock assertions pass again.'

# The old regression fixtures defaulted receipts to today while consuming them
# in prior weeks/months. Supply genuinely eligible receipt dates in local copies.
python3 - "$workdir" <<'PY'
from pathlib import Path
import re
import sys
destination = Path(sys.argv[1])
fixtures = [('nursery_post_transfer_usage_smoke', 'current_date-30'),
            ('monthly_pond_consumption_smoke', "(:'month_start'::date-interval '2 months')::date"),
            ('store_lifecycle_smoke', 'current_date-40'),
            ('store_lifecycle_dependencies_smoke', 'current_date-40'),
            ('farm_reset_dependencies_smoke', 'current_date-40')]
for name, day in fixtures:
    original = Path(f'supabase/tests/{name}.sql').read_text()
    fixture_dates = (f'reset role;\nupdate public.inventory_receipts set record_date={day} '
                     f'where record_date is null or record_date>{day};\nset local role authenticated;\n')
    dated = re.sub(r'(select public\.add_inventory_purchase\([^()]+\)[^\n]*(?:\n|$))',
                   lambda match: match[1] + fixture_dates, original)
    assert dated != original, name
    (destination / f'{name}.sql').write_text(dated)
PY
run_sql "$workdir/nursery_post_transfer_usage_smoke.sql"
echo 'PASS Nursery source/destination ongoing usage and transferred-history protection (eligible historical receipts).'
run_sql "$workdir/monthly_pond_consumption_smoke.sql"
echo 'PASS Monthly consumption totals, corrections, financial permissions, preparation and transfer history (eligible historical receipts).'
for test in daily_other_expenses_smoke store_selection_categories_smoke store_lifecycle_smoke store_lifecycle_dependencies_smoke farm_reset_smoke farm_reset_dependencies_smoke; do
 fixture="supabase/tests/$test.sql"
 if [[ -f "$workdir/$test.sql" ]]; then fixture="$workdir/$test.sql"; fi
 run_sql "$fixture"
 echo "PASS $test (historical receipt dates supplied where needed)"
done

# Verify the exact release update upgrades the documented 1.8.4 schema.
database=dated_upgrade
docker exec "$container" createdb -U postgres -T template0 "$database"
sed '/^create role /d' supabase/tests/local_postgres_bootstrap.sql > "$workdir/bootstrap-existing-roles.sql"
run_sql "$workdir/bootstrap-existing-roles.sql"
for migration in supabase/migrations/*.sql; do
 if [[ "$migration" == *20261212000*.sql ]]; then continue; fi
 run_sql "$migration"
done
cp release/BlueTrace-1.8.7-database-update.sql "$workdir/release-update.sql"
run_sql "$workdir/release-update.sql"
run_sql supabase/tests/store_purchase_usage_dates_smoke.sql
run_sql "$workdir/nursery_post_transfer_usage_smoke.sql"
run_sql "$workdir/monthly_pond_consumption_smoke.sql"
echo 'PASS Exact cumulative 1.8.7 SQL upgrades schema through 1.8.4; dated-stock, nursery and monthly checks pass.'
run_sql "$workdir/release-update.sql"
run_sql supabase/tests/store_purchase_usage_dates_smoke.sql
run_sql "$workdir/nursery_post_transfer_usage_smoke.sql"
run_sql "$workdir/monthly_pond_consumption_smoke.sql"
echo 'PASS Exact cumulative release SQL reapplies safely; dated-stock, nursery and monthly checks still pass.'
cmp release/BlueTrace-1.8.7-database-update.sql "$workdir/release-update.sql"
sha256sum supabase/migrations/202612120003_store_purchase_usage_dates.sql release/BlueTrace-1.8.7-database-update.sql
echo 'PASS Production database was not accessed or modified.'
