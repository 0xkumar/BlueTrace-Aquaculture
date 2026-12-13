#!/usr/bin/env bash
# Isolated local price validation. No production credentials or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-price-tests-$$"
price_test_tmp=$(mktemp -d)
cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$price_test_tmp"; }
trap cleanup EXIT
docker run --rm -d --name "$container" -e POSTGRES_PASSWORD=local-tests-only postgis/postgis:16-3.5 >/dev/null
ready=false
for attempt in $(seq 1 30); do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then ready=true; break; fi
  sleep 1
done
if [ "$ready" != true ]; then echo 'Postgres did not become ready'; exit 1; fi
docker exec "$container" createdb -U postgres -T template0 price_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d price_tests -v ON_ERROR_STOP=1 < "$1" > "$price_test_tmp/log" 2>&1; then
    echo "FAIL $1"; cat "$price_test_tmp/log"; exit 1
  fi
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  # Exercise historical price behavior before the current publication and
  # India-only farm valuation policies intentionally supersede it below.
  if [[ "$migration" == *202611080001_persistent_reference_prices.sql || "$migration" == *202611080002_farm_value_price_policy.sql || "$migration" == *202611080003_running_farm_overview.sql ]]; then continue; fi
  if [[ "$migration" == *202610180001_pond_insights_protocol.sql ]]; then
    run_sql supabase/tests/live_pond_stock_value_smoke.sql
    echo 'PASS legacy stock price calculations before new biological protocol'
  fi
  run_sql "$migration"
  if [[ "$migration" == *202610180002_pond_insights_refinement.sql ]]; then
    run_sql supabase/tests/pond_insights_refinement_smoke.sql
    echo 'PASS biological snapshot/stock refinement at its compatible schema version'
  fi
done
echo 'PASS complete baseline migration sequence'
run_sql supabase/tests/reference_price_batch_smoke.sql
echo 'PASS legacy batch permissions, validation and stale-edit protection'
# Seed rows before the repair to verify automatic backfill, without live data.
cat > "$price_test_tmp/backfill.sql" <<'SQL'
insert into auth.users(id,phone,raw_user_meta_data) values
('f9100000-0000-4000-8000-000000000001','+919710009101','{"full_name":"Price migration fixture"}');
update public.profiles set user_type='ADMIN' where id='f9100000-0000-4000-8000-000000000001';
insert into public.reference_shrimp_prices(id,species,count_value,price_per_kg,market_location,price_date,created_by)
values('f9200000-0000-4000-8000-000000000001','VANNAMEI',77,300,'Backfill',(now() at time zone 'Asia/Kolkata')::date-30,'f9100000-0000-4000-8000-000000000001');
insert into public.reference_shrimp_prices(id,species,count_value,price_per_kg,market_location,price_date,created_by)
values('f9200000-0000-4000-8000-000000000002','VANNAMEI',88,9999,'Backfill future',(now() at time zone 'Asia/Kolkata')::date+1,'f9100000-0000-4000-8000-000000000001');
SQL
run_sql "$price_test_tmp/backfill.sql"
run_sql supabase/migrations/202611080001_persistent_reference_prices.sql
cat > "$price_test_tmp/age-future.sql" <<'SQL'
alter table public.reference_shrimp_prices disable trigger reference_price_list_tracking;
update public.reference_shrimp_prices set price_date=(now() at time zone 'Asia/Kolkata')::date
where id='f9200000-0000-4000-8000-000000000002';
update public.reference_price_lists set price_date=(now() at time zone 'Asia/Kolkata')::date
where market_key='Backfill future';
alter table public.reference_shrimp_prices enable trigger reference_price_list_tracking;
SQL
run_sql "$price_test_tmp/age-future.sql"
run_sql supabase/migrations/202611080001_persistent_reference_prices.sql
cat > "$price_test_tmp/backfill-check.sql" <<'SQL'
do $$ begin
 if not exists(select 1 from public.current_reference_shrimp_prices where id='f9200000-0000-4000-8000-000000000001') then
   raise exception 'FAILED: old prices not backfilled into current view';
 end if;
 if exists(select 1 from public.current_reference_shrimp_prices where id='f9200000-0000-4000-8000-000000000002') then
   raise exception 'FAILED: repair reapplication silently published an aged future row';
 end if;
end $$;
SQL
run_sql "$price_test_tmp/backfill-check.sql"
echo 'PASS existing-price backfill and migration reapplication'
run_sql supabase/tests/reference_price_batch_smoke.sql
run_sql supabase/tests/persistent_reference_prices_smoke.sql
echo 'PASS persistent current lists, complete replacement, empty saves, stock values and access rules'
run_sql supabase/migrations/202611080002_farm_value_price_policy.sql
run_sql supabase/migrations/202611080002_farm_value_price_policy.sql
run_sql supabase/tests/farm_value_price_policy_smoke.sql
echo 'PASS India-only exact Admin rates, count-200 cutoff, cycle isolation and financial permissions'
run_sql supabase/migrations/202611080003_running_farm_overview.sql
run_sql supabase/migrations/202611080003_running_farm_overview.sql
run_sql supabase/tests/running_farm_overview_smoke.sql
echo 'PASS running farm cycle inputs, feed totals, biological estimates and permissions'
# Independent current editors race on the same prior-day list. Exactly one
# succeeds; the other must see the changed expected rows after taking the lock.
for price in 330 440; do
  cat > "$price_test_tmp/race-$price.sql" <<SQL
\\set ON_ERROR_STOP on
\\set VERBOSITY verbose
begin;
select set_config('request.jwt.claim.sub','f9100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.save_current_reference_price_batch('VANNAMEI','Backfill',
 '[{"id":"f9200000-0000-4000-8000-000000000001","count_value":77,"price_per_kg":300}]',
 '[{"id":"f9200000-0000-4000-8000-000000000001","count_value":77,"price_per_kg":$price}]');
select pg_sleep(1);
commit;
SQL
done
docker exec -i "$container" psql -U postgres -d price_tests < "$price_test_tmp/race-330.sql" > "$price_test_tmp/race-330.log" 2>&1 &
first_pid=$!
docker exec -i "$container" psql -U postgres -d price_tests < "$price_test_tmp/race-440.sql" > "$price_test_tmp/race-440.log" 2>&1 &
second_pid=$!
first_status=0
second_status=0
wait "$first_pid" || first_status=$?
wait "$second_pid" || second_status=$?
if [[ "$first_status" -eq "$second_status" ]] || ! rg -q '40001' "$price_test_tmp/race-330.log" "$price_test_tmp/race-440.log"; then
  cat "$price_test_tmp/race-330.log" "$price_test_tmp/race-440.log"
  echo 'FAIL concurrent current-price editors'; exit 1
fi
echo 'PASS concurrent current-price editors reject the stale writer'
