"""Verify the consolidated files against synthetic Supabase-shaped databases.

Uses a local Docker container only, with no network and no exposed ports.
The tests intentionally inject errors to verify transaction rollback.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/release"))
from consolidate_database import (Database, EVIDENCE, FRESH, GAPS, UPGRADE, WATER_ORDER_ONLY_HASHES,
                                  build, catalog, command, identifier, literal, split_sql)

SUITES = """buyer_harvest clean_farm_reset community_qa create_pond_optional_location crop_groups
cycle_pond_edits daily_lab_report_controls daily_other_expenses farm_value_price_policy
harvest_observation_controls hatchery_join inventory_product_archive manual_pond_measurements
multiple_farms nursery_calculation_consistency nursery_post_transfer_usage nursery_transfer_integrity
optional_water_readings persistent_pond_identity persistent_reference_prices pond_activity
pond_boundary_location pond_insights_financial_details pond_location_pin pond_no_cycle_edit
pond_organization pond_preparation reference_price_batch start_cycle_costs store_activity_details
store_activity store_liquid_purchase_units store_manual_feed_bag_weight store_only_treatment_records
store_pl_available_purchases store_pl_balance_value store_purchase_history store_purchase_input_units
store_purchase_packages store_remaining_value store_repricing_pl_cycles store_selection_categories
core_workflows database_consolidation_controls committed_pond_activity_reset""".split()


def bootstrap(database, create_roles=False, managed_defaults=False):
    source = (ROOT / "supabase/tests/local_postgres_bootstrap.sql").read_text()
    if not create_roles:
        source = re.sub(r"^create role .*;\n", "", source, flags=re.M)
    database.sql(source)
    if managed_defaults:
        # Model Supabase's broad default grants, which must not defeat the
        # source's narrower table/column/function grants in a fresh install.
        database.sql("""
alter default privileges in schema public grant all on tables to anon,authenticated,service_role;
alter default privileges in schema public grant all on functions to anon,authenticated,service_role;
""")


def snapshot(database):
    tables = list(database.inventory()["tables"])
    parts = []
    for schema, table in [("public", n) for n in tables] + [
            ("auth", "users"), ("storage", "objects"), ("storage", "buckets")]:
        value = "to_jsonb(t)" + ("-'filters'" if table == "farmer_report_selections" else "")
        parts.append(f"select {literal(schema + '.' + table)} name,coalesce(jsonb_agg({value} order by ({value})::text),'[]'::jsonb) rows from {identifier(schema)}.{identifier(table)} t")
    return database.json("select jsonb_object_agg(name,rows) from (" + " union all ".join(parts) + ") d;")


def assert_failure(database, source, expected):
    try:
        database.sql(source)
    except RuntimeError as error:
        assert expected in str(error), str(error)
    else:
        raise AssertionError("An intentionally rejected SQL file succeeded")


def check_catalog(reference, actual):
    expected, current = reference.inventory(), actual.inventory()
    for section in ("tables", "functions", "triggers"):
        for name, value in expected[section].items():
            if section == "tables" and name == "pond_water_reports":
                assert current[section][name]["hash"] in WATER_ORDER_ONLY_HASHES
                assert set(current[section][name]["columns"].split(',')) == set(value["columns"].split(','))
                continue
            assert current[section].get(name) == value, (section, name)
    canonical, restored = catalog(reference), catalog(actual)
    for section in ("tables", "constraints", "indexes", "policies", "functions", "triggers", "table_grants", "column_grants"):
        for name, value in canonical[section].items():
            assert restored[section].get(name) == value, (section, name)
    assert len(current["functions"]) >= len(expected["functions"])


def current_source_hashes():
    spec = importlib.util.spec_from_file_location("source_review", ROOT / "scripts/release/verify_other_expenses_apks.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.source_hashes()


def concurrency(database):
    # Closed and active pond creation must claim the same normalized name.
    setup = """
insert into auth.users(id,phone,raw_user_meta_data) values
 ('cd100000-0000-4000-8000-000000000001','+919700019921','{"full_name":"Concurrency owner"}');
insert into public.farms(id,owner_user_id,name) values
 ('cd200000-0000-4000-8000-000000000001','cd100000-0000-4000-8000-000000000001','Concurrency farm');
"""
    database.sql(setup)
    prefix = """
begin;
select set_config('request.jwt.claim.sub','cd100000-0000-4000-8000-000000000001',true);
set local role authenticated;
"""
    first = prefix + """
insert into public.ponds(farm_id,name,species,status,area,area_unit,depth,depth_unit,created_by)
 values('cd200000-0000-4000-8000-000000000001','Concurrent pond','VANNAMEI','CLOSED',1,'acre',5,'feet',auth.uid())
 returning 'CLAIMED';
select pg_sleep(1);
commit;
"""
    second = prefix + """
insert into public.ponds(farm_id,name,species,status,area,area_unit,depth,depth_unit,created_by)
 values('cd200000-0000-4000-8000-000000000001',' concurrent POND ','VANNAMEI','ACTIVE',1,'acre',5,'feet',auth.uid());
commit;
"""
    args = ["docker", "exec", "-i", database.container, "psql", "-XqAt", "-U", "postgres", "-d", database.name,
            "-v", "ON_ERROR_STOP=1", "-f", "-"]
    proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    proc.stdin.write(first)
    proc.stdin.close()
    assert any(line.strip() == "CLAIMED" for line in proc.stdout), "First identity claim failed"
    result = subprocess.run(args, input=second, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=15)
    proc.stdout.read()
    assert proc.wait(timeout=15) == 0
    assert result.returncode and "A pond with this name already exists" in result.stdout
    assert database.sql("select count(*) from public.ponds where farm_id='cd200000-0000-4000-8000-000000000001';").strip() == "1"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--image", default="postgis/postgis:17-3.5")
    parser.add_argument("--container", help="Reuse an existing isolated local test container")
    parser.add_argument("--reuse-reference", action="store_true")
    args = parser.parse_args()
    container = args.container or f"bluetrace-consolidation-{os.getpid()}"
    created_container = args.container is None
    EVIDENCE.mkdir(exist_ok=True)
    cases_dir = EVIDENCE / "cases"
    cases_dir.mkdir(exist_ok=True)
    source_before = current_source_hashes()
    report = {"started_at_utc": datetime.now(timezone.utc).isoformat(), "live_database_modified": False,
              "source_unchanged": False, "cases": [], "checks": []}

    def record(label):
        report["checks"].append(label)
        print("PASS: " + label, flush=True)

    def create_db(name, template="template0"):
        command(["docker", "exec", container, "createdb", "-U", "postgres", "-T", template, name])
        return Database(container, name)

    try:
        if created_container:
            command(["docker", "run", "--pull=never", "--rm", "-d", "--network", "none", "--name", container,
                     "-e", "POSTGRES_PASSWORD=local-consolidation-only", args.image])
            for _ in range(30):
                ready = subprocess.run(["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                if ready.returncode == 0:
                    break
                time.sleep(1)
            else:
                raise RuntimeError("Local database did not become ready")
        reference = Database(container, "consolidation_reference")
        installed = Database(container, "consolidation_installed")
        if not args.reuse_reference:
            reference = create_db(reference.name)
            bootstrap(reference, create_roles=created_container)
            installed = create_db(installed.name)
            bootstrap(installed)
            for path in sorted((ROOT / "supabase/migrations").glob("*.sql")):
                reference.sql(path.read_text())
                if path.name not in GAPS:
                    source = path.read_text()
                    if path.name == '202609280001_backdated_feed_and_sodium.sql':
                        # Reproduce the physical column order in the supplied
                        # live report without rebuilding or rearranging data.
                        smart = ROOT / 'supabase/migrations/202610020003_smart_water_context.sql'
                        installed.sql(next(split_sql(smart.read_text())))
                    if path.name == '202610020003_smart_water_context.sql':
                        source = source.replace('add column ', 'add column if not exists ')
                    installed.sql(source)
            from purpose_database_updates import OLD_FEED_RULE
            installed.sql('alter table public.inventory_products drop constraint store_feed_identity; '
                          'alter table public.inventory_products add constraint store_feed_identity '+OLD_FEED_RULE+';')
            record("All repository migrations create the reference; the installed fixture matches the supplied schema before the reset repair")
        build(reference, installed)
        report["database_version"] = reference.sql("select version();").strip()
        report["postgis_version"] = reference.sql("select extensions.postgis_lib_version();").strip()

        fresh = create_db("consolidation_fresh_verified")
        bootstrap(fresh, managed_defaults=True)
        fresh_result = fresh.sql(FRESH.read_text())
        assert fresh_result.strip() == "SUCCESS: BlueTrace fresh database setup complete.", fresh_result
        check_catalog(reference, fresh)
        record("Fresh SQL restores final schema, 311 functions, triggers, constraints, indexes, policies and client grants")
        assert fresh.sql("select count(*) from public.feed_products;").strip() == "0"
        assert fresh.sql("select count(*) from public.profiles;").strip() == "0"
        assert fresh.sql("select count(*) from public.application_catalog_items;").strip() == "12"
        assert fresh.sql("select n.nspname from pg_extension e join pg_namespace n on n.oid=e.extnamespace where e.extname='pgcrypto';").strip() == "extensions"
        assert fresh.sql("select count(*) from storage.buckets where id in ('business-logos','community-photos') and not public;").strip() == "2"
        record("Fresh setup contains required configuration and private Storage buckets; no demo users, farms or feed products")

        upgrade = create_db("consolidation_upgraded_verified", installed.name)
        # Keep real-looking historical records, including two same-name ponds,
        # without relying on private farm/profile data from the live project.
        upgrade.sql("""
create function public.rls_auto_enable() returns event_trigger language plpgsql as $$begin null; end$$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('cc100000-0000-4000-8000-000000000001','+919700019931','{"full_name":"Legacy fixture owner"}'),
 ('cc100000-0000-4000-8000-000000000002','+919700019932','{"full_name":"Legacy Read worker"}');
insert into public.farms(id,owner_user_id,name) values
 ('cc200000-0000-4000-8000-000000000001','cc100000-0000-4000-8000-000000000001','Legacy fixture farm');
insert into public.ponds(id,farm_id,name,status,species,created_by,area,area_unit,depth,depth_unit) values
 ('cc300000-0000-4000-8000-000000000001','cc200000-0000-4000-8000-000000000001','Legacy duplicated pond','CLOSED','VANNAMEI','cc100000-0000-4000-8000-000000000001',1,'acre',5,'feet'),
 ('cc300000-0000-4000-8000-000000000002','cc200000-0000-4000-8000-000000000001','Legacy duplicated pond','ACTIVE','VANNAMEI','cc100000-0000-4000-8000-000000000001',1,'acre',5,'feet');
insert into public.farm_members(id,farm_id,user_id,role,default_permission_level,status) values
 ('cc400000-0000-4000-8000-000000000001','cc200000-0000-4000-8000-000000000001',
  'cc100000-0000-4000-8000-000000000002','WORKER','READ','ACTIVE');
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level) values
 ('cc400000-0000-4000-8000-000000000001','cc300000-0000-4000-8000-000000000002','READ');
insert into storage.objects(bucket_id,name) values('business-logos','cc100000-0000-4000-8000-000000000001/retained-fixture.png');
""")
        fixture = (ROOT / "supabase/tests/core_workflows_smoke.sql").read_text().replace("rollback;", "commit;")
        upgrade.sql(fixture)
        before = snapshot(upgrade)
        # Force a failure after ALTER/CREATE/security changes, before commit.
        failing = UPGRADE.read_text().replace("\nCOMMIT;", "\nDO $$BEGIN RAISE EXCEPTION 'injected rollback check'; END$$;\nCOMMIT;")
        assert_failure(upgrade, failing, "injected rollback check")
        assert before == snapshot(upgrade)
        assert upgrade.inventory()["tables"] == installed.inventory()["tables"]
        record("Forced failure after DDL rolls back all changes and retains every existing row")
        result = upgrade.sql(UPGRADE.read_text())
        assert result.strip() == "SUCCESS: BlueTrace database upgrade complete. Existing data preserved.", result
        assert before == snapshot(upgrade)
        check_catalog(reference, upgrade)
        assert "rls_auto_enable()" in upgrade.inventory()["functions"]
        record("Upgrade preserves all existing rows, legacy duplicate ponds, quantities, costs, access assignments and platform helper")
        upgrade.sql(UPGRADE.read_text())
        assert before == snapshot(upgrade)
        check_catalog(reference, upgrade)
        record("Reapplying the upgrade succeeds without changing data or duplicating schema objects")
        for database in [fresh, upgrade]:
            prior = snapshot(database)
            assert_failure(database, FRESH.read_text(), "Fresh setup requires an empty application schema")
            assert prior == snapshot(database)
        record("Fresh setup refuses existing projects, including its own second installation, without changing rows")
        auth_only = create_db("consolidation_auth_only")
        bootstrap(auth_only)
        auth_only.sql("insert into auth.users(id,phone) values('cb100000-0000-4000-8000-000000000001','+919700019941');")
        assert_failure(auth_only, FRESH.read_text(), "Fresh setup requires a new project without Auth users")
        assert not auth_only.inventory()['tables']
        assert auth_only.sql('select count(*) from auth.users;').strip() == '1'
        assert_failure(auth_only, UPGRADE.read_text(), "BlueTrace schema check failed for tables")
        assert not auth_only.inventory()['tables']
        record("Both SQL files reject the wrong starting state and preserve an existing Auth-only account")

        drift = create_db("consolidation_drift", installed.name)
        drift.sql("create or replace function public.is_farm_member(p_farm uuid) returns boolean language sql stable security definer set search_path=public as $$select false$$;")
        assert_failure(drift, UPGRADE.read_text(), "BlueTrace schema check failed for functions")
        assert drift.inventory()["tables"] == installed.inventory()["tables"]
        record("Unexpected backend function versions are rejected before any upgrade writes")
        extra_policy = create_db("consolidation_extra_policy", installed.name)
        extra_policy.sql("create policy unexpected_public_access on public.ponds for select to authenticated using(true);")
        assert_failure(extra_policy, UPGRADE.read_text(), "Unexpected policy on an application table")
        assert extra_policy.inventory()["tables"] == installed.inventory()["tables"]
        record("An unknown app-table policy is rejected instead of silently weakening tenant access")

        templates = {"fresh": fresh.name, "upgrade": upgrade.name}
        # Don't leave synthetic preservation records in per-suite templates.
        clean_upgrade = create_db("consolidation_upgrade_clean", installed.name)
        clean_upgrade.sql(UPGRADE.read_text())
        templates["upgrade"] = clean_upgrade.name

        def run_case(pair):
            mode, index, suite = pair
            name = f"consolidation_case_{mode}_{index}"
            database = create_db(name, templates[mode])
            path = ROOT / f"supabase/tests/{suite}_smoke.sql"
            started = time.monotonic()
            try:
                text = database.sql(path.read_text())
                result = {"mode": mode, "suite": suite, "passed": True}
            except Exception as error:
                text = str(error)
                result = {"mode": mode, "suite": suite, "passed": False}
            finally:
                command(["docker", "exec", container, "dropdb", "-U", "postgres", "--force", name])
            result["seconds"] = round(time.monotonic() - started, 2)
            (cases_dir / f"{mode}-{suite}.log").write_text(text)
            print(("PASS " if result["passed"] else "FAIL ") + mode + ": " + suite, flush=True)
            return result

        work = [(mode, i, suite) for mode in templates for i, suite in enumerate(SUITES)]
        with ThreadPoolExecutor(max_workers=2) as pool:
            for result in pool.map(run_case, work):
                report["cases"].append(result)
        assert all(r["passed"] for r in report["cases"]), "Some workflow suites failed; inspect cases/*.log"
        record(f"All {len(SUITES)} current workflow suites pass against BOTH the fresh setup and upgraded schema")
        for mode in templates:
            database = create_db("consolidation_race_" + mode, templates[mode])
            concurrency(database)
        record("Concurrent closed/active normalized-name claims create exactly one physical pond on both paths")
        assert current_source_hashes() == source_before
        report["source_unchanged"] = True
        report["success"] = True
        record("App source, UI, routes, assets and native configuration remain unchanged")
    finally:
        report["finished_at_utc"] = datetime.now(timezone.utc).isoformat()
        report["passed_suites"] = sum(r["passed"] for r in report["cases"])
        report["failed_suites"] = sum(not r["passed"] for r in report["cases"])
        report["files"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in [UPGRADE, FRESH] if p.exists()}
        (EVIDENCE / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
        if created_container:
            subprocess.run(["docker", "rm", "-f", container], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
