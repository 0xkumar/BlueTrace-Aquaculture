#!/usr/bin/env bash
# Isolated local validation. No production credentials or exposed ports.
set -euo pipefail
cd "$(dirname "$0")/.."
container="aqualedger-pond-tests-$$"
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
# template0 lets PostGIS install in extensions, just as it does in Supabase.
docker exec "$container" createdb -U postgres -T template0 pond_tests
run_sql() {
  if ! docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "$1" > "$log" 2>&1; then
    echo "FAIL $1"; cat "$log"; exit 1
  fi
  echo "PASS $1"
}
run_sql supabase/tests/local_postgres_bootstrap.sql
for migration in supabase/migrations/*.sql; do
  # Validate older full-panel fixtures before installing optional water readings.
  if [[ "$migration" == *202611120001_optional_water_readings.sql ]]; then continue; fi
  # Preserve historical outside-product fixtures, then enforce Store-only Feed
  # and Treatment on the final schema after compatibility upgrades below.
  if [[ "$migration" == *202611090001_store_only_feed_records.sql || "$migration" == *202611090002_store_only_treatment_records.sql ]]; then continue; fi
  # Store correction tests require the final costing and cycle-edit schema.
  if [[ "$migration" == *202611010001_store_entry_edits.sql ]]; then continue; fi
  # Running cycle editing/sharing requires the final crop and costing schema.
  if [[ "$migration" == *20261031*.sql || "$migration" == *202611100001_pond_blocks_and_stars.sql ]]; then continue; fi
  # Store-only economics supersedes the legacy priced-outside expectations.
  # Apply it after all historical upgrade/release fixtures below.
  if [[ "$migration" == *202610280004_manual_pond_measurements.sql || "$migration" == *202610280003_daily_lab_report_controls.sql || "$migration" == *202610280002_harvest_observation_controls.sql || "$migration" == *202610280001_sampling_observation_controls.sql || "$migration" == *202610270001_store_only_economics.sql || "$migration" == *202610270002_store_only_nursery_costs.sql || "$migration" == *202610270003_today_first_pond_insights.sql ]]; then continue; fi
  # The final DOC0 protocol intentionally changes historical test expectations.
  # Exercise legacy repairs first, then apply and test the new protocol last.
  if [[ "$migration" == *202610260002_history_harvest_buyers.sql || "$migration" == *202610260001_nursery_shift_measurements.sql || "$migration" == *202610250001_cycle_overview_categories.sql || "$migration" == *202610230002_pond_weight_stages.sql || "$migration" == *202610230001_pond_cycle_history.sql || "$migration" == *202610220006_store_pl_landed_cost.sql || "$migration" == *202610220005_start_cycle_store_pl.sql || "$migration" == *202610180001_pond_insights_protocol.sql || "$migration" == *202610180002_pond_insights_refinement.sql || "$migration" == *202610220002_retire_growth_benchmark.sql ]]; then continue; fi
  if [[ "$migration" == *202610020001_pond_access_hardening.sql ]]; then
    run_sql supabase/tests/pond_access_upgrade_setup.sql
    run_sql "$migration"
    run_sql supabase/tests/pond_access_upgrade_check.sql
  elif [[ "$migration" == *202610020002_water_report_parameters.sql ]]; then
    run_sql supabase/tests/water_report_upgrade_setup.sql
    run_sql "$migration"
    run_sql supabase/tests/water_report_upgrade_check.sql
  elif [[ "$migration" == *202610040001_restore_daily_feed_save_rpc.sql ]]; then
    run_sql supabase/tests/feed_save_restore_setup.sql
    run_sql "$migration"
    run_sql "$migration" # Re-running the SQL Editor repair must remain safe.
    run_sql supabase/tests/feed_save_restore_check.sql
    run_sql supabase/verify_feed_save_rpc.sql
  elif [[ "$migration" == *202610040003_treatment_optional_price.sql ]]; then
    run_sql supabase/tests/treatment_optional_price_upgrade_setup.sql
    run_sql "$migration"
    run_sql "$migration" # The repair is safe in SQL Editor after a missed migration.
    run_sql supabase/tests/treatment_optional_price_upgrade_check.sql
  elif [[ "$migration" == *202610050001_shift_day_feed_edits_and_pond_names.sql ]]; then
    run_sql supabase/tests/shift_day_upgrade_setup.sql
    run_sql "$migration"
    run_sql "$migration" # Re-running the manual SQL Editor upgrade is safe.
    run_sql supabase/tests/shift_day_upgrade_check.sql
  elif [[ "$migration" == *202610220004_store_pl_purchases.sql || "$migration" == *202610220003_repair_outside_feed_catalog.sql || "$migration" == *202610220001_store_feed_codes_and_dates.sql || "$migration" == *202610210006_microbiology_report.sql || "$migration" == *202610210005_add_water_report.sql || "$migration" == *202610210004_tray_observation_deletion.sql || "$migration" == *202610210003_tray_feed_selection.sql || "$migration" == *202610210001_record_deletion.sql || "$migration" == *202610210002_compact_feeding_tray.sql || "$migration" == *202610200001_inline_pond_records.sql || "$migration" == *202610200002_outside_feed_catalog.sql || "$migration" == *202610080002_simple_manual_feed.sql || "$migration" == *202610080003_manage_inventory_stock.sql || "$migration" == *202610090001_store_restock_and_usage.sql || "$migration" == *202610090002_store_batch_usage.sql || "$migration" == *202610120002_reference_price_batch.sql || "$migration" == *202610130001_live_pond_stock_value.sql || "$migration" == *202610130002_revised_stock_value_pricing.sql || "$migration" == *202610130003_five_rupee_stock_value_pricing.sql ]]; then
    run_sql "$migration"
    run_sql "$migration" # A manual SQL Editor update can be rerun.
  else
    run_sql "$migration"
  fi
done
run_sql release/BlueTrace-1.5.83-database-update.sql
run_sql release/BlueTrace-1.5.83-database-update.sql
run_sql release/BlueTrace-1.5.62-database-update.sql
run_sql release/BlueTrace-1.5.62-database-update.sql
run_sql release/BlueTrace-1.5.63-database-update.sql
run_sql release/BlueTrace-1.5.63-database-update.sql
run_sql supabase/migrations/202610120001_store_stock_history.sql
run_sql supabase/migrations/202610120001_store_stock_history.sql
run_sql release/BlueTrace-1.5.90-database-update.sql
run_sql release/BlueTrace-1.5.90-database-update.sql
run_sql release/BlueTrace-1.5.91-database-update.sql
run_sql release/BlueTrace-1.5.91-database-update.sql
run_sql release/BlueTrace-1.5.92-database-update.sql
run_sql release/BlueTrace-1.5.92-database-update.sql
run_sql release/BlueTrace-1.5.93-database-update.sql
run_sql release/BlueTrace-1.5.93-database-update.sql
run_sql release/BlueTrace-1.5.94-database-update.sql
run_sql release/BlueTrace-1.5.94-database-update.sql
for test in store_pl_purchases_smoke store_feed_codes_dates_smoke microbiology_report_smoke add_water_report_smoke tray_observation_deletion_smoke tray_feed_selection_smoke compact_tray_and_delete_smoke inline_pond_records_smoke live_pond_stock_value_smoke reference_price_batch_smoke store_stock_history_smoke pond_owner_isolation quick_input_smoke pond_initial_costs_smoke start_cycle_costs_smoke pond_cycle_creation_smoke inventory_smoke inventory_removal_smoke store_restock_usage_smoke store_batch_usage_smoke manual_feed_smoke simple_manual_feed_smoke nursery_shifting_smoke smart_water_context_smoke feed_derived_biomass_smoke buyer_harvest_smoke expert_safety_smoke community_qa_smoke; do
  run_sql "supabase/tests/$test.sql"
done
# Independent database sessions race a pond feed save against a supplier return.
run_sql supabase/tests/store_concurrency_setup.sql
feed_race_log=$(mktemp)
remove_race_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_concurrency_feed.sql > "$feed_race_log" 2>&1 &
feed_race_pid=$!
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_concurrency_remove.sql > "$remove_race_log" 2>&1 &
remove_race_pid=$!
feed_race_result=0
remove_race_result=0
wait "$feed_race_pid" || feed_race_result=$?
wait "$remove_race_pid" || remove_race_result=$?
if [[ "$feed_race_result" -eq 0 && "$remove_race_result" -eq 0 ]] || [[ "$feed_race_result" -ne 0 && "$remove_race_result" -ne 0 ]]; then
  cat "$feed_race_log" "$remove_race_log"
  rm -f "$feed_race_log" "$remove_race_log"
  echo 'FAIL concurrent Store feed/removal race'
  exit 1
fi
run_sql supabase/tests/store_concurrency_check.sql
rm -f "$feed_race_log" "$remove_race_log"
echo 'PASS concurrent Store feed/removal race'
# Different package sizes of the same product race through one stock history.
run_sql supabase/tests/store_history_concurrency_setup.sql
history_manager_log=$(mktemp)
history_owner_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_history_concurrency_manager.sql > "$history_manager_log" 2>&1 &
history_manager_pid=$!
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_history_concurrency_owner.sql > "$history_owner_log" 2>&1 &
history_owner_pid=$!
history_result=0
wait "$history_manager_pid" || history_result=1
wait "$history_owner_pid" || history_result=1
if [[ "$history_result" -ne 0 ]]; then
  cat "$history_manager_log" "$history_owner_log"
  rm -f "$history_manager_log" "$history_owner_log"
  echo 'FAIL concurrent Store additions'
  exit 1
fi
run_sql supabase/tests/store_history_concurrency_check.sql
rm -f "$history_manager_log" "$history_owner_log"
echo 'PASS concurrent Store additions'

# Two PL removals compete for one balance. Exactly one may consume that stock.
run_sql supabase/tests/store_pl_concurrency_setup.sql
pl_remove_one_log=$(mktemp)
pl_remove_two_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_pl_concurrency_remove_one.sql > "$pl_remove_one_log" 2>&1 &
pl_remove_one_pid=$!
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_pl_concurrency_remove_two.sql > "$pl_remove_two_log" 2>&1 &
pl_remove_two_pid=$!
pl_remove_one_result=0
pl_remove_two_result=0
wait "$pl_remove_one_pid" || pl_remove_one_result=$?
wait "$pl_remove_two_pid" || pl_remove_two_result=$?
if [[ "$pl_remove_one_result" -eq 0 && "$pl_remove_two_result" -eq 0 ]] || [[ "$pl_remove_one_result" -ne 0 && "$pl_remove_two_result" -ne 0 ]]; then
  cat "$pl_remove_one_log" "$pl_remove_two_log"
  rm -f "$pl_remove_one_log" "$pl_remove_two_log"
  echo 'FAIL concurrent PL removals'
  exit 1
fi
run_sql supabase/tests/store_pl_concurrency_check.sql
rm -f "$pl_remove_one_log" "$pl_remove_two_log"
echo 'PASS concurrent PL removals'

run_sql supabase/migrations/202610180001_pond_insights_protocol.sql
run_sql supabase/migrations/202610180001_pond_insights_protocol.sql
run_sql supabase/tests/pond_insights_protocol_smoke.sql
run_sql supabase/migrations/202610180002_pond_insights_refinement.sql
run_sql supabase/migrations/202610180002_pond_insights_refinement.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql
run_sql release/BlueTrace-1.5.81-database-update.sql
run_sql release/BlueTrace-1.5.81-database-update.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql

# Preserve an actual old comparison, then retire capture after all historical
# benchmark/DOC upgrades have run. Test repeatability and the live protocol.
run_sql supabase/tests/retire_growth_benchmark_setup.sql
run_sql supabase/migrations/202610220002_retire_growth_benchmark.sql
run_sql supabase/migrations/202610220002_retire_growth_benchmark.sql
run_sql release/BlueTrace-1.5.95-database-update.sql
run_sql release/BlueTrace-1.5.95-database-update.sql
run_sql supabase/tests/retire_growth_benchmark_smoke.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql

# Reproduce the exact live outside-feed error on the latest schema, then prove
# both the focused repair and the single cumulative SQL Editor package fix it.
# Only the local test database intentionally receives the older Save service.
run_sql supabase/migrations/202610200001_inline_pond_records.sql
run_sql supabase/tests/outside_feed_catalog_repair_setup.sql
run_sql supabase/tests/outside_feed_catalog_legacy_check.sql
run_sql supabase/migrations/202610220003_repair_outside_feed_catalog.sql
run_sql supabase/migrations/202610220003_repair_outside_feed_catalog.sql
run_sql supabase/tests/outside_feed_catalog_repair_check.sql
run_sql supabase/migrations/202610200001_inline_pond_records.sql
run_sql supabase/tests/outside_feed_catalog_legacy_check.sql
run_sql release/BlueTrace-1.5.96-database-update.sql
run_sql release/BlueTrace-1.5.96-database-update.sql
run_sql supabase/tests/outside_feed_catalog_repair_check.sql
run_sql supabase/tests/store_feed_codes_dates_smoke.sql
run_sql supabase/tests/retire_growth_benchmark_smoke.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql

# The current cumulative SQL Editor package must be repeatable and preserve PL
# balances already recorded above, alongside pending earlier releases.
run_sql release/BlueTrace-1.5.97-database-update.sql
run_sql release/BlueTrace-1.5.97-database-update.sql
run_sql supabase/tests/store_pl_purchases_smoke.sql
run_sql supabase/tests/store_pl_concurrency_check.sql
run_sql supabase/tests/outside_feed_catalog_repair_check.sql
run_sql supabase/tests/retire_growth_benchmark_smoke.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql

# Start Cycle is deliberately applied after legacy DOC0 repair files. Its
# combined SQL package must be repeatable and preserve existing Store balances.
run_sql supabase/migrations/202610220005_start_cycle_store_pl.sql
run_sql supabase/migrations/202610220005_start_cycle_store_pl.sql
run_sql release/BlueTrace-1.5.98-database-update.sql
run_sql release/BlueTrace-1.5.98-database-update.sql
run_sql supabase/tests/start_cycle_store_pl_smoke.sql
run_sql supabase/tests/outside_feed_catalog_repair_check.sql
run_sql supabase/tests/retire_growth_benchmark_smoke.sql
run_sql supabase/tests/pond_insights_refinement_smoke.sql
run_sql supabase/tests/store_pl_concurrency_check.sql
run_sql supabase/tests/start_cycle_store_pl_concurrency_setup.sql
# Both starts use different ponds and request IDs but share one farm balance.
# A separate race checks a start against the existing manual Store removal.
for scenario in starts manual; do
  if [[ "$scenario" == starts ]]; then
    cycle_race_one=supabase/tests/start_cycle_store_pl_concurrency_one.sql
    cycle_race_two=supabase/tests/start_cycle_store_pl_concurrency_two.sql
  else
    cycle_race_one=supabase/tests/start_cycle_store_pl_concurrency_cycle.sql
    cycle_race_two=supabase/tests/start_cycle_store_pl_concurrency_remove.sql
  fi
  cycle_one_log=$(mktemp)
  cycle_two_log=$(mktemp)
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "$cycle_race_one" > "$cycle_one_log" 2>&1 &
  cycle_one_pid=$!
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "$cycle_race_two" > "$cycle_two_log" 2>&1 &
  cycle_two_pid=$!
  cycle_one_result=0
  cycle_two_result=0
  wait "$cycle_one_pid" || cycle_one_result=$?
  wait "$cycle_two_pid" || cycle_two_result=$?
  if [[ "$cycle_one_result" -eq 0 && "$cycle_two_result" -eq 0 ]] || [[ "$cycle_one_result" -ne 0 && "$cycle_two_result" -ne 0 ]]; then
    cat "$cycle_one_log" "$cycle_two_log"
    rm -f "$cycle_one_log" "$cycle_two_log"
    echo "FAIL concurrent Start Cycle $scenario race"
    exit 1
  fi
  rm -f "$cycle_one_log" "$cycle_two_log"
  echo "PASS concurrent Start Cycle $scenario race"
done
run_sql supabase/tests/start_cycle_store_pl_concurrency_check.sql

# Upgrade actual pre-cost PL ledger rows, repeat safely, then exercise money
# conservation, aggregate removal, expense rollback and report integration.
run_sql supabase/tests/store_pl_landed_cost_upgrade_setup.sql
run_sql release/BlueTrace-1.5.99-database-update-from-1.5.97.sql
run_sql release/BlueTrace-1.5.99-database-update-from-1.5.97.sql
run_sql supabase/migrations/202610220006_store_pl_landed_cost.sql
run_sql supabase/migrations/202610220006_store_pl_landed_cost.sql
run_sql supabase/tests/store_pl_landed_cost_smoke.sql
run_sql supabase/tests/store_pl_landed_cost_concurrency_setup.sql
pl_cost_cycle_log=$(mktemp)
pl_cost_remove_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_pl_landed_cost_concurrency_cycle.sql > "$pl_cost_cycle_log" 2>&1 &
pl_cost_cycle_pid=$!
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/store_pl_landed_cost_concurrency_remove.sql > "$pl_cost_remove_log" 2>&1 &
pl_cost_remove_pid=$!
pl_cost_cycle_result=0
pl_cost_remove_result=0
wait "$pl_cost_cycle_pid" || pl_cost_cycle_result=$?
wait "$pl_cost_remove_pid" || pl_cost_remove_result=$?
if [[ "$pl_cost_cycle_result" -eq 0 && "$pl_cost_remove_result" -eq 0 ]] || [[ "$pl_cost_cycle_result" -ne 0 && "$pl_cost_remove_result" -ne 0 ]]; then
  cat "$pl_cost_cycle_log" "$pl_cost_remove_log"
  rm -f "$pl_cost_cycle_log" "$pl_cost_remove_log"
  echo 'FAIL concurrent PL cost allocation/removal race'
  exit 1
fi
rm -f "$pl_cost_cycle_log" "$pl_cost_remove_log"
echo 'PASS concurrent PL cost allocation/removal race'
run_sql supabase/tests/store_pl_landed_cost_concurrency_check.sql
# Reapplying the incremental SQL must preserve already allocated cost exactly.
run_sql release/BlueTrace-1.5.99-database-update-from-1.5.97.sql
run_sql release/BlueTrace-1.5.99-database-update-from-1.5.97.sql
run_sql supabase/migrations/202610220006_store_pl_landed_cost.sql
run_sql supabase/tests/store_pl_landed_cost_concurrency_check.sql

# Upgrade legacy three-year pond data, preserve permanent links across reruns,
# and verify cycle isolation, historical snapshots and financial permissions.
run_sql supabase/tests/pond_cycle_history_upgrade_setup.sql
run_sql release/BlueTrace-1.6.0-database-update-from-1.5.97.sql
run_sql supabase/migrations/202610230001_pond_cycle_history.sql
run_sql supabase/tests/pond_cycle_history_repeat_setup.sql
run_sql release/BlueTrace-1.6.0-database-update-from-1.5.97.sql
run_sql release/BlueTrace-1.6.0-database-update-from-1.5.97.sql
run_sql supabase/tests/pond_cycle_history_repeat_check.sql
if [[ "${BLUETRACE_EXPORT_POND_HISTORY_FIXTURE:-0}" == 1 ]]; then
  mkdir -p apps/mobile_flutter/test/fixtures
  docker exec -i "$container" psql -U postgres -d pond_tests -qAt -v ON_ERROR_STOP=1 <<'SQL' > apps/mobile_flutter/test/fixtures/pond_cycle_history_rpc.json
do $$ begin perform set_config('request.jwt.claim.sub','af100000-0000-0000-0000-000000000001',false); end $$;
select jsonb_pretty(public.get_pond_cycle_history('af300000-0000-0000-0000-000000000001','af400000-0000-0000-0000-000000000007'));
SQL
fi
run_sql supabase/tests/pond_cycle_history_smoke.sql

# Current Pond Overview/Insights boundary: estimates remain available through
# DOC45; count-only starts DOC46. Exercise migration and SQL Editor reruns.
run_sql supabase/migrations/202610230002_pond_weight_stages.sql
run_sql supabase/migrations/202610230002_pond_weight_stages.sql
run_sql release/BlueTrace-1.6.3-database-update-from-1.6.0.sql
run_sql release/BlueTrace-1.6.3-database-update-from-1.6.0.sql
run_sql supabase/tests/pond_weight_stages_smoke.sql

# Archive category snapshots are metadata only and stay stable across reruns.
run_sql supabase/tests/cycle_overview_categories_upgrade_setup.sql
run_sql supabase/migrations/202610250001_cycle_overview_categories.sql
run_sql supabase/tests/cycle_overview_categories_repeat_setup.sql
run_sql supabase/migrations/202610250001_cycle_overview_categories.sql
run_sql release/BlueTrace-1.6.9-database-update-from-1.6.3.sql
run_sql release/BlueTrace-1.6.9-database-update-from-1.6.3.sql
run_sql supabase/tests/cycle_overview_categories_smoke.sql
run_sql supabase/tests/cycle_overview_combined_upgrade_setup.sql
run_sql release/BlueTrace-1.6.9-database-update-from-1.6.0.sql
run_sql release/BlueTrace-1.6.9-database-update-from-1.6.0.sql
run_sql supabase/tests/pond_weight_stages_smoke.sql
run_sql supabase/tests/cycle_overview_categories_smoke.sql

# The latest water entry update must also work after older downloadable repairs.
run_sql release/BlueTrace-1.5.92-database-update.sql
run_sql supabase/tests/add_water_report_smoke.sql

# Measured existing-pond nursery shifts preserve exact inputs and access rules.
run_sql supabase/migrations/202610260001_nursery_shift_measurements.sql
run_sql supabase/migrations/202610260001_nursery_shift_measurements.sql
run_sql supabase/tests/nursery_shift_measurements_smoke.sql
run_sql supabase/tests/cycle_overview_categories_smoke.sql

# Latest report repair must retain saved buyer names and financial redaction.
run_sql supabase/migrations/202610260002_history_harvest_buyers.sql
run_sql supabase/migrations/202610260002_history_harvest_buyers.sql
run_sql release/BlueTrace-1.6.16-database-update-from-1.6.15.sql
run_sql release/BlueTrace-1.6.16-database-update-from-1.6.15.sql
run_sql release/BlueTrace-1.6.16-database-update-from-1.6.9.sql
run_sql release/BlueTrace-1.6.16-database-update-from-1.6.9.sql
run_sql supabase/tests/history_harvest_buyers_smoke.sql
run_sql supabase/tests/nursery_shift_measurements_smoke.sql

# Only Store-backed feed/treatments contribute money. Reapply after all older
# downloadable repairs, then exercise saved legacy prices and FIFO corrections.
run_sql supabase/migrations/202610270001_store_only_economics.sql
run_sql supabase/migrations/202610270002_store_only_nursery_costs.sql
run_sql release/BlueTrace-store-only-economics-database-update.sql
run_sql release/BlueTrace-store-only-economics-database-update.sql
run_sql supabase/tests/store_only_economics_smoke.sql
run_sql supabase/tests/store_only_nursery_costs_smoke.sql

# Current biological estimates prefer today's feed without changing the dated
# stale-count protocol exercised by the older migration fixtures above.
run_sql supabase/migrations/202610270003_today_first_pond_insights.sql
run_sql supabase/migrations/202610270003_today_first_pond_insights.sql
run_sql release/BlueTrace-store-and-insights-database-update.sql
run_sql release/BlueTrace-store-and-insights-database-update.sql
run_sql supabase/tests/today_first_pond_insights_smoke.sql
run_sql supabase/tests/store_only_economics_smoke.sql
run_sql supabase/tests/store_only_nursery_costs_smoke.sql

# Sampling corrections rebuild estimates and growth from surviving samples.
run_sql supabase/migrations/202610280001_sampling_observation_controls.sql
run_sql supabase/migrations/202610280001_sampling_observation_controls.sql
run_sql supabase/tests/sampling_observation_controls_smoke.sql
run_sql supabase/tests/today_first_pond_insights_smoke.sql

# Harvest correction/deletion retains exact revenue, dates and permissions.
run_sql supabase/migrations/202610280002_harvest_observation_controls.sql
run_sql supabase/migrations/202610280002_harvest_observation_controls.sql
run_sql supabase/tests/harvest_observation_controls_smoke.sql
# Water and Microbiology each allow one report per pond/day, with editable
# revisions and deletion reflected in current history.
run_sql supabase/migrations/202610280003_daily_lab_report_controls.sql
run_sql supabase/migrations/202610280003_daily_lab_report_controls.sql
run_sql release/BlueTrace-1.6.31-observation-controls-database-update.sql
run_sql release/BlueTrace-1.6.31-observation-controls-database-update.sql
run_sql supabase/tests/daily_lab_report_controls_smoke.sql

run_sql supabase/tests/daily_lab_report_concurrency_setup.sql
for kind in water microbiology; do
  lab_one_log=$(mktemp)
  lab_two_log=$(mktemp)
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "supabase/tests/daily_lab_report_concurrency_${kind}_1.sql" > "$lab_one_log" 2>&1 &
  lab_one_pid=$!
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "supabase/tests/daily_lab_report_concurrency_${kind}_2.sql" > "$lab_two_log" 2>&1 &
  lab_two_pid=$!
  lab_one_status=0
  lab_two_status=0
  wait "$lab_one_pid" || lab_one_status=$?
  wait "$lab_two_pid" || lab_two_status=$?
  if [[ "$lab_one_status" -eq "$lab_two_status" ]] || ! rg -q 'Only one report of this type per pond per day|deadlock detected' "$lab_one_log" "$lab_two_log"; then
    cat "$lab_one_log" "$lab_two_log"
    exit 1
  fi
  rm -f "$lab_one_log" "$lab_two_log"
done
run_sql supabase/tests/daily_lab_report_concurrency_check.sql

# A new RPC and an older direct-insert client race for the same pond/day.
run_sql supabase/tests/harvest_observation_concurrency_setup.sql
harvest_one_log=$(mktemp)
harvest_two_log=$(mktemp)
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/harvest_observation_concurrency_one.sql > "$harvest_one_log" 2>&1 &
harvest_one_pid=$!
docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < supabase/tests/harvest_observation_concurrency_two.sql > "$harvest_two_log" 2>&1 &
harvest_two_pid=$!
harvest_one_status=0
harvest_two_status=0
wait "$harvest_one_pid" || harvest_one_status=$?
wait "$harvest_two_pid" || harvest_two_status=$?
if [[ "$harvest_one_status" -eq "$harvest_two_status" ]] || ! rg -q 'Only one harvest per pond per day' "$harvest_one_log" "$harvest_two_log"; then
  cat "$harvest_one_log" "$harvest_two_log"
  exit 1
fi
rm -f "$harvest_one_log" "$harvest_two_log"
run_sql supabase/tests/harvest_observation_concurrency_check.sql

# Validate manual pond measurements after the historical compatibility fixtures.
run_sql supabase/migrations/202610280004_manual_pond_measurements.sql
run_sql supabase/migrations/202610280004_manual_pond_measurements.sql
run_sql supabase/tests/manual_pond_measurements_smoke.sql

# SQL Editor deployments can lack the newer membership permission column.
# Exercise the complete downloadable repair against that older table shape.
# Verify purchase history after historical bundles and before the deliberately
# downgraded legacy-permission fixture.
run_sql supabase/migrations/202610290001_store_purchase_history_prices.sql
run_sql supabase/migrations/202610290001_store_purchase_history_prices.sql
run_sql supabase/tests/store_purchase_history_smoke.sql
run_sql supabase/migrations/202610300003_store_purchase_input_units.sql
run_sql supabase/migrations/202610300003_store_purchase_input_units.sql
run_sql supabase/tests/store_purchase_input_units_smoke.sql
run_sql supabase/migrations/202610300001_inventory_product_archive.sql
run_sql supabase/migrations/202610300002_store_remaining_value.sql
run_sql supabase/migrations/202610300002_store_remaining_value.sql
run_sql supabase/tests/store_remaining_value_smoke.sql

# Exercise owner edits and read-only sharing on the complete modern schema,
# before the intentional legacy permission-column downgrade below.
run_sql supabase/migrations/202610310001_cycle_pond_edits.sql
run_sql supabase/migrations/202610310001_cycle_pond_edits.sql
run_sql supabase/migrations/202610310002_cycle_sharing.sql
run_sql supabase/migrations/202610310002_cycle_sharing.sql
run_sql supabase/tests/cycle_pond_edits_smoke.sql
run_sql supabase/tests/cycle_sharing_smoke.sql
run_sql supabase/migrations/202611100001_pond_blocks_and_stars.sql
run_sql supabase/migrations/202611100001_pond_blocks_and_stars.sql
run_sql supabase/tests/pond_organization_smoke.sql
run_sql supabase/tests/cycle_pond_edits_concurrency_setup.sql
for race_pair in 'one two' 'cycle remove'; do
  read -r first_writer second_writer <<< "$race_pair"
  first_log=$(mktemp)
  second_log=$(mktemp)
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "supabase/tests/cycle_pond_edits_concurrency_${first_writer}.sql" > "$first_log" 2>&1 &
  first_pid=$!
  docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "supabase/tests/cycle_pond_edits_concurrency_${second_writer}.sql" > "$second_log" 2>&1 &
  second_pid=$!
  first_status=0
  second_status=0
  wait "$first_pid" || first_status=$?
  wait "$second_pid" || second_status=$?
  if [[ "$first_status" -eq "$second_status" ]] || ! rg -qi 'not enough.*PL|insufficient.*PL|exceed.*PL' "$first_log" "$second_log"; then
    cat "$first_log" "$second_log"
    rm -f "$first_log" "$second_log"
    exit 1
  fi
  rm -f "$first_log" "$second_log"
done
run_sql supabase/tests/cycle_pond_edits_concurrency_check.sql
run_sql supabase/migrations/202611010001_store_entry_edits.sql
run_sql supabase/migrations/202611010001_store_entry_edits.sql
run_sql supabase/tests/store_entry_edits_smoke.sql
run_sql supabase/tests/store_repricing_nursery_smoke.sql
run_sql supabase/tests/store_repricing_identity_smoke.sql
run_sql supabase/tests/store_repricing_pl_cycles_smoke.sql
run_sql supabase/migrations/202611090001_store_only_feed_records.sql
run_sql supabase/migrations/202611090001_store_only_feed_records.sql
run_sql supabase/tests/store_only_feed_records_smoke.sql
run_sql supabase/migrations/202611090002_store_only_treatment_records.sql

run_sql supabase/migrations/202611090002_store_only_treatment_records.sql
run_sql supabase/tests/store_only_treatment_records_smoke.sql
run_sql supabase/tests/store_stock_history_legacy_setup.sql
run_sql release/BlueTrace-1.5.66-database-update-fixed.sql
run_sql release/BlueTrace-1.5.66-database-update-fixed.sql
# Reproduce a failed SQL Editor transaction, then repair it in the same session.
repair_input=$(mktemp)
cat > "$repair_input" <<'SQL'
\set ON_ERROR_STOP off
begin;
select m.default_permission_level from public.farm_members m limit 1;
\set ON_ERROR_STOP on
SQL
cat release/BlueTrace-1.5.66-database-update-fixed.sql >> "$repair_input"
if ! docker exec -i "$container" psql -U postgres -d pond_tests -v ON_ERROR_STOP=1 < "$repair_input" > "$log" 2>&1; then
  cat "$log"
  rm -f "$repair_input"
  echo 'FAIL Store repair after aborted transaction'
  exit 1
fi
rm -f "$repair_input"
echo 'PASS Store repair after aborted transaction'
run_sql supabase/tests/store_stock_history_legacy_check.sql

# The legacy compatibility fixture intentionally drops a permission column used
# by modern pond writers. Keep the latest costing policy installable afterwards
# without running modern write tests on that deliberately downgraded schema.
run_sql release/BlueTrace-store-only-economics-database-update.sql
run_sql release/BlueTrace-store-only-economics-database-update.sql
run_sql release/BlueTrace-store-and-insights-database-update.sql
run_sql release/BlueTrace-store-and-insights-database-update.sql

# Reapply the final sampling cache selectors after older compatibility bundles.
run_sql supabase/migrations/202610280001_sampling_observation_controls.sql
run_sql supabase/migrations/202610280001_sampling_observation_controls.sql

run_sql supabase/migrations/202610280002_harvest_observation_controls.sql
run_sql supabase/migrations/202610280002_harvest_observation_controls.sql

run_sql supabase/migrations/202610280003_daily_lab_report_controls.sql
run_sql supabase/migrations/202610280003_daily_lab_report_controls.sql

# Keep the final database state aligned with the current pond creation flow.
run_sql supabase/migrations/202610280004_manual_pond_measurements.sql

# Restore the current purchase-history response after legacy repair bundles.
run_sql supabase/migrations/202610290001_store_purchase_history_prices.sql

# Restore catalog visibility and current FIFO stock valuation after legacy
# bundles replace the older stock RPC.
run_sql supabase/migrations/202610300001_inventory_product_archive.sql
run_sql supabase/migrations/202610300002_store_remaining_value.sql
run_sql supabase/migrations/202610300003_store_purchase_input_units.sql
run_sql supabase/migrations/202610310001_cycle_pond_edits.sql
run_sql supabase/migrations/202610310002_cycle_sharing.sql
run_sql supabase/migrations/202611010001_store_entry_edits.sql
run_sql supabase/migrations/202611010001_store_entry_edits.sql
run_sql supabase/migrations/202611090001_store_only_feed_records.sql
run_sql supabase/migrations/202611090002_store_only_treatment_records.sql

# Restore optional water readings and editable notes after legacy report bundles.
# Write behavior is covered on the intact schema by test-optional-water-reports.sh.
run_sql supabase/migrations/202611120001_optional_water_readings.sql
run_sql supabase/migrations/202611120001_optional_water_readings.sql
