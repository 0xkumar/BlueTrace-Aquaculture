"""Exercise pond identity protection using synthetic data and no live backend."""

import json
import os
from pathlib import Path
import subprocess
import time


ROOT = Path(__file__).resolve().parents[1]
CONTAINER = f"bluetrace-pond-identity-{os.getpid()}"
DATABASE = "pond_identity"
REPAIR = ROOT / "supabase/migrations/202612170001_persistent_pond_identity.sql"


def command(args, input_text=None):
    result = subprocess.run(
        args, input=input_text, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, timeout=180,
    )
    if result.returncode:
        raise RuntimeError(result.stdout[-6000:])
    return result.stdout


def psql_args():
    return ["docker", "exec", "-i", CONTAINER, "psql", "-qAt", "-U", "postgres",
            "-d", DATABASE, "-v", "ON_ERROR_STOP=1"]


def sql(text):
    return command(psql_args(), text)


def file(path):
    try:
        return sql(path.read_text())
    except RuntimeError as error:
        raise RuntimeError(f"{path.name}: {error}") from error


SNAPSHOT = """
select jsonb_build_object(
  'ponds',(select jsonb_agg(to_jsonb(p) order by p.id) from public.ponds p),
  'cycles',(select jsonb_agg(to_jsonb(c) order by c.id) from public.pond_crop_cycles c),
  'stockings',(select jsonb_agg(to_jsonb(s) order by s.id) from public.pond_seed_stockings s),
  'transfers',(select jsonb_agg(to_jsonb(t) order by t.id) from public.pond_nursery_transfers t),
  'allocations',(select jsonb_agg(to_jsonb(a) order by a.transfer_id) from public.pond_nursery_transfer_allocations a)
);
"""


def main():
    try:
        command(["docker", "run", "--pull=never", "--rm", "-d", "--network", "none",
                 "--name", CONTAINER, "-e", "POSTGRES_PASSWORD=local-tests-only",
                 "postgis/postgis:16-3.5"])
        for _ in range(30):
            ready = subprocess.run(
                ["docker", "exec", CONTAINER, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            if ready.returncode == 0:
                break
            time.sleep(1)
        else:
            raise RuntimeError("Local Postgres did not become ready")
        command(["docker", "exec", CONTAINER, "createdb", "-U", "postgres", "-T", "template0", DATABASE])
        file(ROOT / "supabase/tests/local_postgres_bootstrap.sql")
        before = None
        for migration in sorted((ROOT / "supabase/migrations").glob("*.sql")):
            if migration.name == "202612130001_nursery_transfer_integrity.sql":
                file(ROOT / "supabase/tests/nursery_integrity_upgrade_setup.sql")
                print("PASS: Older nursery save reproduces a duplicate destination ID.", flush=True)
            if migration == REPAIR:
                before = sql(SNAPSHOT)
            file(migration)
        assert before == sql(SNAPSHOT), "Identity protection rewrote historical records"
        file(REPAIR)
        assert before == sql(SNAPSHOT), "Reapplying identity protection rewrote historical records"
        print("PASS: Upgrade and reapplication preserve every existing pond, cycle, stocking and transfer.", flush=True)
        file(ROOT / "supabase/tests/nursery_integrity_upgrade_check.sql")
        for name in ["persistent_pond_identity_smoke", "create_pond_optional_location_smoke",
                     "pond_no_cycle_edit_smoke", "pond_preparation_smoke", "nursery_transfer_integrity_smoke"]:
            file(ROOT / f"supabase/tests/{name}.sql")
            print(f"PASS: {name}", flush=True)

        # Validate the diagnostic on an actual synthetic legacy transfer.
        old_id, new_id = sql("select previous_destination_pond_id,destination_pond_id from public.pond_nursery_transfers where id='df040000-0000-0000-0000-000000000001';").strip().split("|")
        diagnostic = (ROOT / "release/BlueTrace-pond-identity-provenance-read-only.sql").read_text()
        diagnostic = diagnostic.replace("b9075f62-e0f7-441d-956d-4dffe2a44768", "df020000-0000-0000-0000-000000000001")
        diagnostic = diagnostic.replace("d6b883ab-0cc6-4ae5-b99f-224d8ca9ecf0", old_id)
        diagnostic = diagnostic.replace("f8443af1-f2ff-41c6-aa30-7cf8c9e12750", new_id)
        result = json.loads(sql(diagnostic))
        assert len(result["pond_records"]) == 2
        assert result["nursery_transfers"][0]["legacy_destination_clone"]
        assert result["nursery_save_reuses_existing_destination"]
        print("PASS: Read-only provenance correctly identifies the legacy clone and current identity-preserving save.", flush=True)

        # A CLOSED claim must also serialize a concurrent ACTIVE claim.
        first_sql = """
begin;
select set_config('request.jwt.claim.sub','df010000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.ponds(id,farm_id,name,species,status,created_by,area,area_unit,depth,depth_unit) values(
 'ef090000-0000-0000-0000-000000000001','df020000-0000-0000-0000-000000000001',
 'Concurrent identity','VANNAMEI','CLOSED',auth.uid(),1,'acre',5,'feet') returning 'IDENTITY_CLAIMED';
select pg_sleep(1);
commit;
"""
        first = subprocess.Popen(psql_args(), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True)
        first.stdin.write(first_sql)
        first.stdin.close()
        claimed = False
        for line in first.stdout:
            if line.strip() == "IDENTITY_CLAIMED":
                claimed = True
                break
        assert claimed, "First concurrent claim failed"
        second_sql = """
begin;
select set_config('request.jwt.claim.sub','df010000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.ponds(id,farm_id,name,species,status,created_by,area,area_unit,depth,depth_unit) values(
 'ef090000-0000-0000-0000-000000000002','df020000-0000-0000-0000-000000000001',
 ' concurrent IDENTITY ','VANNAMEI','ACTIVE',auth.uid(),1,'acre',5,'feet');
commit;
"""
        second = subprocess.run(psql_args(), input=second_sql, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=15)
        first.stdout.read()
        assert first.wait(timeout=15) == 0
        assert second.returncode != 0 and "A pond with this name already exists" in second.stdout
        assert sql("select count(*) from public.ponds where lower(btrim(name))='concurrent identity';").strip() == "1"
        print("PASS: Concurrent closed/active normalized-name claims produce exactly one physical pond.", flush=True)
    finally:
        subprocess.run(["docker", "rm", "-f", CONTAINER], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
