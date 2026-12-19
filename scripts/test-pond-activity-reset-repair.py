"""Test the focused repair and reset/save races using isolated synthetic data.

Loads the verified fresh schema locally, restores the three pre-repair function
definitions to model an existing project, then installs the focused SQL. Never
accepts a backend URL or connects to a hosted database.
"""

from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/release"))
from consolidate_database import Database, FRESH, catalog, command
sys.path.insert(0, str(ROOT / "scripts"))
from importlib import import_module
verification = import_module("test-database-consolidation")

MIGRATION = ROOT / "supabase/migrations/202612180001_pond_activity_farm_reset.sql"
RELEASE = ROOT / "release/BlueTrace-pond-activity-reset-repair.sql"
EVIDENCE = ROOT / "release/pond-activity-reset-repair-20261218"


def original_function(path, name):
    source = (ROOT / "supabase/migrations" / path).read_text()
    start = source.index("create or replace function public." + name + "(")
    return source[start:source.index("end $$;", start) + len("end $$;")]


def connection(database):
    return ["docker", "exec", "-i", database.container, "psql", "-XqAt", "-U", "postgres",
            "-d", database.name, "-v", "ON_ERROR_STOP=1", "-f", "-"]


def holding_transaction(database, source, marker):
    process = subprocess.Popen(connection(database), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True)
    process.stdin.write(source + f"\nselect '{marker}';\nselect pg_sleep(2);\ncommit;\n")
    process.stdin.close()
    for line in process.stdout:
        if line.strip() == marker:
            return process
    raise AssertionError("Transaction failed before synchronization: " + str(process.wait()))


def finish(process):
    output = process.stdout.read()
    assert process.wait(timeout=15) == 0, output


ACTOR = "ad120000-0000-0000-0000-000000000001"
FARM = "ad220000-0000-0000-0000-000000000001"
POND = "ad320000-0000-0000-0000-000000000001"
PREFIX = f"""
begin;
set local lock_timeout='8s';
set local statement_timeout='12s';
select set_config('request.jwt.claim.sub','{ACTOR}',true);
set local role authenticated;
"""
CREATE_POND = f"""select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ad320000-0000-0000-0000-000000000002','farm_id','{FARM}','name','Concurrent new pond',
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);"""
CREATE_PRODUCT = f"""select public.add_store_purchase('ad520000-0000-0000-0000-000000000002',
 '{FARM}','Feed','Concurrent feed','Concurrent feed',null,1,'bags',25,'bags',2500,'2',current_date);"""
RESET = f"""select public.reset_farm_data_cleanly('ad620000-0000-0000-0000-000000000001',
 '{FARM}','Concurrent reset farm');"""


def check_race(database, operation, writer_first):
    database.sql((ROOT / "supabase/tests/clean_farm_reset_concurrency_setup.sql").read_text())
    if operation == "report":
        write = (ROOT / "supabase/tests/clean_farm_reset_concurrency_save.sql").read_text()
        write = write[:write.rindex("commit;")]
        # Hold the pond before the insert, making reset wait while the insert's
        # Pond Activity FK checks its farm. Reproduces the original lock order.
        process = holding_transaction(database, write, "WRITE_DONE") if writer_first else None
        if writer_first:
            database.sql(PREFIX + RESET + "commit;")
            finish(process)
        else:
            process = holding_transaction(database, PREFIX + RESET, "RESET_DONE")
            result = subprocess.run(connection(database), input="\\set VERBOSITY verbose\n" + write + "commit;",
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=15)
            assert result.returncode and any(code in result.stdout for code in ("42501", "22023")), result.stdout
            finish(process)
    else:
        write = CREATE_POND if operation == "pond" else CREATE_PRODUCT
        if writer_first:
            process = holding_transaction(database, PREFIX + write, "WRITE_DONE")
            database.sql(PREFIX + RESET + "commit;")
            finish(process)
        else:
            process = holding_transaction(database, PREFIX + RESET, "RESET_DONE")
            verification.assert_failure(database, PREFIX + write + "commit;", "This farm workspace was reset")
            finish(process)
    database.sql((ROOT / "supabase/tests/clean_farm_reset_concurrency_check.sql").read_text())
    assert database.sql(f"select count(*) from public.pond_activity_events where farm_id='{FARM}';").strip() == "0"
    assert database.sql(f"select count(*) from public.ponds where farm_id='{FARM}';").strip() == "0"
    assert database.sql(f"select count(*) from public.inventory_products where farm_id='{FARM}';").strip() == "0"


def report_insert_during_reset(database):
    """Writer holds a pond; reset must wait without blocking activity's FK."""
    database.sql((ROOT / "supabase/tests/clean_farm_reset_concurrency_setup.sql").read_text())
    source = (ROOT / "supabase/tests/clean_farm_reset_concurrency_save.sql").read_text()
    args = connection(database)
    writer = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    writer.stdin.write(source)
    writer.stdin.close()
    deadline = time.monotonic() + 8
    while database.sql("select exists(select 1 from pg_locks where locktype='advisory' and classid=845321 and objid=1 and granted);").strip() != "t":
        assert time.monotonic() < deadline, "Writer did not acquire its pond lock"
        time.sleep(0.05)
    database.sql(PREFIX + RESET + "commit;")
    finish(writer)
    database.sql((ROOT / "supabase/tests/clean_farm_reset_concurrency_check.sql").read_text())
    assert database.sql(f"select count(*) from public.pond_activity_events where farm_id='{FARM}';").strip() == "0"


def main():
    EVIDENCE.mkdir(exist_ok=True)
    report = {"started_at_utc": datetime.now(timezone.utc).isoformat(), "live_database_modified": False, "checks": []}
    container = f"bluetrace-activity-reset-{os.getpid()}"

    def record(label):
        report["checks"].append(label)
        print("PASS: " + label, flush=True)

    def create(name, template="template0"):
        command(["docker", "exec", container, "createdb", "-U", "postgres", "-T", template, name])
        return Database(container, name)

    try:
        command(["docker", "run", "--pull=never", "--rm", "-d", "--network", "none", "--name", container,
                 "-e", "POSTGRES_PASSWORD=local-repair-only", "postgis/postgis:17-3.5"])
        for _ in range(30):
            ready = subprocess.run(["docker", "exec", container, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if ready.returncode == 0:
                break
            time.sleep(1)
        else:
            raise RuntimeError("Local database did not become ready")
        base = create("repair_installed")
        verification.bootstrap(base, create_roles=True, managed_defaults=True)
        base.sql(FRESH.read_text())
        for path, name in [("202612140001_clean_farm_reset.sql", "reset_farm_data"),
                           ("202612150004_pond_activity.sql", "capture_pond_activity"),
                           ("202611290003_complete_farm_reset.sql", "guard_reset_workspace_write")]:
            base.sql(original_function(path, name))
        source = (ROOT / "supabase/tests/committed_pond_activity_reset_smoke.sql").read_text()
        broken = create("repair_reproduce", base.name)
        verification.assert_failure(broken, source, 'pond_activity_events_farm_id_fkey')
        record("Original saved-data FK failure reproduced before applying the focused repair")

        # A real saved pond and activity are present while the patch is installed.
        preserve = create("repair_preserve", base.name)
        preserve.sql((ROOT / "supabase/tests/clean_farm_reset_concurrency_setup.sql").read_text())
        before = verification.snapshot(preserve)
        schema_before = catalog(preserve)
        assert RELEASE.read_bytes() == MIGRATION.read_bytes()
        for _ in range(2):
            result = preserve.sql(RELEASE.read_text())
            assert result.strip() == "SUCCESS: Farm reset now clears Pond Activity safely. Existing records were not changed."
            assert verification.snapshot(preserve) == before
        schema_after = catalog(preserve)
        for section in schema_before:
            if section != "functions":
                assert schema_before[section] == schema_after[section], section
        changed = {name for name in schema_before["functions"] if schema_before["functions"][name] != schema_after["functions"][name]}
        assert changed == {"reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)",
                           "capture_pond_activity()", "guard_reset_workspace_write()"}, changed
        record("Installing and reapplying the focused patch preserves every saved row, FK, policy, trigger and API signature")
        drift = create("repair_drift", base.name)
        drift.sql("create or replace function public.capture_pond_activity() returns trigger language plpgsql security definer set search_path='' as $$begin return null; end$$;")
        prior = catalog(drift)
        verification.assert_failure(drift, RELEASE.read_text(), "differ from the verified version")
        assert catalog(drift) == prior
        record("Unknown reset/activity versions are refused atomically")
        base.sql(RELEASE.read_text())
        fixed = create("repair_committed", base.name)
        output = fixed.sql(source)
        (EVIDENCE / "committed-reset.log").write_text(output)
        record("Committed Add/Edit/Delete, deleted-pond history, rollback, other-farm isolation, permissions, retry and future logging pass")

        # Model records that predate persistent identity protection, then install
        # that protection before actually resetting them. No production trigger
        # or constraint is disabled by the repair itself.
        legacy = create("repair_legacy_duplicates", base.name)
        legacy_source = (ROOT / "supabase/tests/farm_reset_smoke.sql").read_text()
        legacy_source = legacy_source.replace("begin;", "drop trigger prevent_duplicate_pond_identity on public.ponds;\nbegin;", 1)
        boundary = "select set_config('request.jwt.claim.sub','fafa1000-0000-0000-0000-000000000001',true);"
        identity = (ROOT / "supabase/migrations/202612170001_persistent_pond_identity.sql").read_text()
        legacy_source = legacy_source.replace(boundary, "commit;\n" + identity + "\nbegin;\n" + boundary, 1)
        (EVIDENCE / "legacy-duplicates-reset.log").write_text(legacy.sql(legacy_source))
        record("Saved legacy closed/active duplicate names, archived ancestors, sharing and repeated resets work with identity protection enabled")

        populated = create("repair_populated_farm", base.name)
        fixture = (ROOT / "supabase/tests/core_workflows_smoke.sql").read_text().replace("rollback;", "commit;")
        populated.sql(fixture)
        other_before = populated.sql("select jsonb_agg(to_jsonb(p) order by id) from public.ponds p where farm_id='cf200000-0000-4000-8000-000000000002';")
        populated.sql("""
begin;
select set_config('request.jwt.claim.sub','cf100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.reset_farm_data_cleanly('cf900000-0000-4000-8000-000000000001','cf200000-0000-4000-8000-000000000001','Core farm A');
commit;
""")
        assert other_before == populated.sql("select jsonb_agg(to_jsonb(p) order by id) from public.ponds p where farm_id='cf200000-0000-4000-8000-000000000002';")
        assert populated.sql("select count(*) from public.pond_activity_events where farm_id='cf200000-0000-4000-8000-000000000001';").strip() == "0"
        assert populated.sql("select count(*) from public.farms where id='cf200000-0000-4000-8000-000000000001';").strip() == "0"
        record("A committed farm with feed, stock purchases, sampling, financials and nursery transfers resets; the other farm survives")

        report_insert_during_reset(create("repair_report_during", base.name))
        record("Report saved while reset waits for its pond completes without a farm-FK deadlock; all target records are removed")
        for operation in ("pond", "product"):
            for writer_first in (True, False):
                database = create(f"repair_race_{operation}_{writer_first}", base.name)
                check_race(database, operation, writer_first)
                record(f"Concurrent {operation} creation: {'save before reset is included' if writer_first else 'reset before save rejects the stale farm'}")
        delayed = create("repair_race_report_late", base.name)
        check_race(delayed, "report", False)
        record("A delayed pond report cannot recreate data after reset")
        report["success"] = True
        report["database_version"] = base.sql("select version();").strip()
        report["postgis_version"] = base.sql("select extensions.postgis_lib_version();").strip()
    finally:
        report["finished_at_utc"] = datetime.now(timezone.utc).isoformat()
        report["files"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in (MIGRATION, RELEASE)}
        (EVIDENCE / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
        subprocess.run(["docker", "rm", "-f", container], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
