"""Build SQL Editor files from final catalogs in isolated local test databases.

Never accepts a Supabase URL or connects to the live project. The reference is
all repository migrations in order; the installed fixture reproduces the user's
December 2026 schema report, before the new Pond Activity reset repair.
"""

import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "release/database-consolidation-20261217"
UPGRADE = ROOT / "release/BlueTrace-current-project-upgrade-2026-12-18.sql"
FRESH = ROOT / "release/BlueTrace-fresh-project-setup-2026-12-18.sql"
GAPS = {
    "202609220003_fix_application_recorded_timezone.sql",
    "202610020001_pond_access_hardening.sql",
    "202611180001_saved_report_filters.sql",
    "202612120003_store_purchase_usage_dates.sql",
    "202612170001_persistent_pond_identity.sql",
    "202612180001_pond_activity_farm_reset.sql",
    "202612180002_pond_access_validation_upgrade.sql",
    "202612180003_application_timestamps_upgrade.sql",
    "202612180004_saved_report_filters_upgrade.sql",
    "202612180005_store_purchase_dates_upgrade.sql",
    "202612180006_feed_bag_weights_upgrade.sql",
    "202612180007_api_permissions_upgrade.sql",
}
CONFIG_TABLES = ["platform_settings", "feed_rules", "growth_benchmarks", "growth_benchmark_days"]
# Same names/types/defaults/nullability, verified using the supplied column
# order. Manual SQL installed the water context fields earlier in this project.
WATER_ORDER_ONLY_HASHES = ["d722fe65cc9b7e69457a19a618c64bdf", "bf3e073ebde394a10574db6c2d17b5f6"]


def command(args, data=None):
    result = subprocess.run(args, input=data, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=180)
    if result.returncode:
        raise RuntimeError(result.stderr[-7000:] + result.stdout[-1000:])
    return result.stdout


def literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def identifier(value):
    return '"' + value.replace('"', '""') + '"'


def split_sql(source):
    """Split dump statements without splitting quoted function/DO bodies."""
    start = index = 0
    quote = None
    block_depth = 0
    line_comment = False
    while index < len(source):
        if line_comment:
            if source[index] == "\n":
                line_comment = False
            index += 1
        elif block_depth:
            if source.startswith("/*", index):
                block_depth += 1
                index += 2
            elif source.startswith("*/", index):
                block_depth -= 1
                index += 2
            else:
                index += 1
        elif quote:
            if source.startswith(quote, index):
                if quote in ("'", '"') and source.startswith(quote * 2, index):
                    index += 2
                else:
                    index += len(quote)
                    quote = None
            elif source[index] == "\\" and quote == "'":
                # Dumps use standard strings; also tolerate E'...' in source.
                index += 2
            else:
                index += 1
        elif source.startswith("--", index):
            line_comment = True
            index += 2
        elif source.startswith("/*", index):
            block_depth = 1
            index += 2
        elif source[index] in ("'", '"'):
            quote = source[index]
            index += 1
        elif source[index] == "$" and (match := re.match(r"\$(?:[A-Za-z_][A-Za-z_0-9]*)?\$", source[index:])):
            quote = match.group()
            index += len(quote)
        elif source[index] == ";":
            statement = source[start:index + 1].strip()
            statement = re.sub(r"\A(?:\s*--[^\n]*(?:\n|$))*", "", statement).strip()
            if statement:
                yield statement
            index += 1
            start = index
        else:
            index += 1
    tail = re.sub(r"\A(?:\s*--[^\n]*(?:\n|$))*", "", source[start:]).strip()
    if quote or block_depth:
        raise ValueError("Unterminated SQL quote/comment")
    if tail:
        raise ValueError("SQL dump has an unterminated statement")


class Database:
    def __init__(self, container, name):
        self.container, self.name = container, name

    def sql(self, source):
        return command(["docker", "exec", "-i", self.container, "psql", "-XqAt", "-U", "postgres",
                        "-d", self.name, "-v", "ON_ERROR_STOP=1", "-f", "-"], source)

    def json(self, query):
        return json.loads(self.sql(query))

    def dump(self, *options):
        source = command(["docker", "exec", self.container, "pg_dump", "-U", "postgres",
                          "-d", self.name, "--no-owner", "--no-comments", *options])
        # pg_dump 17 security metacommands are for psql, not SQL Editor.
        return "\n".join(line for line in source.splitlines() if not line.startswith("\\"))

    def inventory(self):
        # Supabase exposes extension defaults through its extensions search
        # path. Normalize catalog deparsing when the local fixture installed
        # pgcrypto in public instead of the managed extensions namespace.
        return json.loads(self.sql("SET search_path=public,extensions;\n" +
                                   (ROOT / "release/BlueTrace-database-consolidation-read-only.sql").read_text()))


def catalog(database):
    functions = database.json("""
select jsonb_object_agg(signature,jsonb_build_object('definition',definition,'identity',identity,'grants',grants)) from (
 select format('%I(%s)',p.proname,pg_get_function_identity_arguments(p.oid)) signature,
 pg_get_functiondef(p.oid) definition, p.oid::regprocedure::text identity,
 jsonb_build_object('PUBLIC',exists(select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
   where a.grantee=0 and a.privilege_type='EXECUTE'),
   'anon',has_function_privilege('anon',p.oid,'EXECUTE'),
   'authenticated',has_function_privilege('authenticated',p.oid,'EXECUTE')) grants
 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prokind='f'
 and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass and d.objid=p.oid and d.deptype='e')
) f;
""")
    constraints = database.json("""
select jsonb_object_agg(c.relname||'.'||co.conname,jsonb_build_object(
 'table',c.relname,'name',co.conname,'definition',pg_get_constraintdef(co.oid,true)))
from pg_constraint co join pg_class c on c.oid=co.conrelid
join pg_namespace n on n.oid=c.relnamespace where n.nspname='public';
""")
    triggers = database.json("""
select jsonb_object_agg(n.nspname||'.'||c.relname||'.'||t.tgname,jsonb_build_object(
 'schema',n.nspname,'table',c.relname,'name',t.tgname,'definition',pg_get_triggerdef(t.oid),'enabled',t.tgenabled))
from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
where not t.tgisinternal and n.nspname in ('public','auth');
""")
    indexes = database.json("""
select jsonb_object_agg(indexname,indexdef) from pg_indexes where schemaname='public';
""")
    policies = database.json("""
select jsonb_object_agg(schemaname||'.'||tablename||'.'||policyname,jsonb_build_object(
 'schema',schemaname,'table',tablename,'name',policyname,'permissive',permissive,
 'roles',roles,'command',cmd,'using',qual,'check',with_check))
from pg_policies where schemaname in ('public','storage');
""")
    tables = database.json("""
select jsonb_object_agg(c.relname,jsonb_build_object('rls',c.relrowsecurity,'force_rls',c.relforcerowsecurity,
 'columns',(select jsonb_agg(a.attname order by a.attname) from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped)))
from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='r';
""")
    table_grants = database.json("""
select jsonb_object_agg(c.relname||'/'||r.name||'/'||v.name,has_table_privilege(r.name,c.oid,v.name))
from pg_class c join pg_namespace n on n.oid=c.relnamespace
cross join (values ('anon'),('authenticated')) r(name)
cross join (values ('SELECT'),('INSERT'),('UPDATE'),('DELETE'),('TRUNCATE'),('REFERENCES'),('TRIGGER')) v(name)
where n.nspname='public' and c.relkind='r';
""")
    column_grants = database.json("""
select jsonb_object_agg(c.relname||'/'||a.attname||'/'||r.name||'/'||v.name,has_column_privilege(r.name,c.oid,a.attnum,v.name))
from pg_class c join pg_namespace n on n.oid=c.relnamespace
join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
cross join (values ('anon'),('authenticated')) r(name)
cross join (values ('SELECT'),('INSERT'),('UPDATE'),('REFERENCES')) v(name)
where n.nspname='public' and c.relkind='r';
""")
    return {"functions": functions, "constraints": constraints, "triggers": triggers,
            "indexes": indexes, "policies": policies, "tables": tables,
            "table_grants": table_grants, "column_grants": column_grants}


def policy_preflight(meta):
    known = json.dumps(list(meta['policies']), separators=(',', ':'))
    tables = json.dumps(list(meta['tables']), separators=(',', ':'))
    return f"""
-- An extra permissive policy can reopen access even after known policies are fixed.
DO $policies$ DECLARE unexpected text; BEGIN
 SELECT schemaname||'.'||tablename||'.'||policyname INTO unexpected
 FROM pg_policies WHERE schemaname='public' AND {literal(tables)}::jsonb ? tablename
   AND NOT {literal(known)}::jsonb ? (schemaname||'.'||tablename||'.'||policyname) LIMIT 1;
 IF unexpected IS NOT NULL THEN
  RAISE EXCEPTION 'Unexpected policy on an application table: %. Review this policy before upgrading.',unexpected;
 END IF;
END $policies$;
"""


def policy_sql(policy):
    table = identifier(policy["schema"]) + "." + identifier(policy["table"])
    name = identifier(policy["name"])
    roles = ",".join("PUBLIC" if r == "public" else identifier(r) for r in policy["roles"])
    source = f"DROP POLICY IF EXISTS {name} ON {table};\nCREATE POLICY {name} ON {table} AS {policy['permissive']} FOR {policy['command']} TO {roles}"
    if policy["using"] is not None:
        source += f" USING ({policy['using']})"
    if policy["check"] is not None:
        source += f" WITH CHECK ({policy['check']})"
    return source + ";"


def security_sql(meta, statements):
    result = ["-- Restore the repository's API grants, including column-only privileges.",
              "-- Supabase's trusted service role and unrelated schemas are retained."]
    for name, table in sorted(meta["tables"].items()):
        relation = "public." + identifier(name)
        columns = ",".join(map(identifier, table["columns"]))
        result += [f"REVOKE ALL ON TABLE {relation} FROM PUBLIC,anon,authenticated;",
                   f"REVOKE ALL ({columns}) ON TABLE {relation} FROM PUBLIC,anon,authenticated;",
                   f"ALTER TABLE {relation} {'ENABLE' if table['rls'] else 'DISABLE'} ROW LEVEL SECURITY;"]
    for function in meta["functions"].values():
        result.append(f"REVOKE ALL ON FUNCTION public.{function['identity']} FROM PUBLIC,anon,authenticated;")
        for role, granted in function["grants"].items():
            if granted:
                result.append(f"GRANT EXECUTE ON FUNCTION public.{function['identity']} TO {role};")
    for statement in statements:
        if statement.startswith("GRANT ") and (" ON TABLE public." in statement or " ON SEQUENCE public." in statement):
            result.append(statement)
    for policy in meta["policies"].values():
        result.append(policy_sql(policy))
    return "\n".join(result)


def inventory_check(target, installed=None):
    """Fail closed before/after writes if a known object has unexpected drift."""
    sections = []
    for kind in ("tables", "functions", "triggers"):
        expected = {}
        for name, value in target[kind].items():
            new = value["hash"] if kind == "tables" else value
            allowed = [new]
            if kind == "tables" and name == "pond_water_reports":
                allowed = list(WATER_ORDER_ONLY_HASHES)
            if installed is not None:
                old = installed[kind].get(name)
                old = old["hash"] if kind == "tables" and old else old
                if old and old not in allowed:
                    allowed.append(old)
                if old is None:
                    allowed.append(None)
            expected[name] = allowed
        sections.append((kind, expected))
    payload = json.dumps(dict(sections), separators=(",", ":"))
    # Reuse precisely the hash algorithm that was run by the user.
    diagnostic = (ROOT / "release/BlueTrace-database-consolidation-read-only.sql").read_text()
    body = diagnostic[diagnostic.index("with table_shapes"):diagnostic.index(" as diagnostic;")]
    return f"""
DO $verify$
DECLARE expected jsonb := {literal(payload)}::jsonb; actual jsonb;
 section text; item record; actual_hash jsonb;
BEGIN
 {body} INTO actual;
 FOREACH section IN ARRAY ARRAY['tables','functions','triggers'] LOOP
  FOR item IN SELECT key,value FROM jsonb_each(expected->section) LOOP
   actual_hash := coalesce(CASE WHEN section='tables' THEN actual->section->item.key->'hash'
     ELSE actual->section->item.key END,'null'::jsonb);
   IF NOT item.value @> jsonb_build_array(actual_hash) THEN
    RAISE EXCEPTION 'BlueTrace schema check failed for %: %. No partial upgrade has been committed.',section,item.key
      USING ERRCODE='55000';
   END IF;
  END LOOP;
 END LOOP;
END $verify$;
"""


def build(reference, installed):
    from purpose_database_updates import OLD_FEED_RULE, feed_rule_sql
    EVIDENCE.mkdir(exist_ok=True)
    target, old = reference.inventory(), installed.inventory()
    meta, previous = catalog(reference), catalog(installed)
    public_dump = reference.dump("--schema=public", "--schema-only")
    statements = list(split_sql(public_dump))
    canonical = {key: {name: value for name, value in data.items()} for key, data in meta.items()}
    (EVIDENCE / "canonical-catalog.json").write_text(json.dumps(canonical, indent=2) + "\n")
    (EVIDENCE / "installed-catalog.json").write_text(json.dumps(previous, indent=2) + "\n")

    # Assert the reconstruction agrees with every well-formed supplied body hash.
    supplied = defaultdict(list)
    for line in (EVIDENCE / "installed-function-hashes.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            name, value = line.split()
            supplied[name].append(value)
    matches, unavailable = 0, []
    for signature, value in old["functions"].items():
        name = signature.split("(")[0]
        if value in supplied[name]:
            matches += 1
        elif not any(len(h) == 32 for h in supplied[name]):
            unavailable.append(name)
        else:
            raise ValueError(f"Installed reconstruction disagrees with supplied function: {signature}")
    assert matches == 300, matches
    supplied_tables = dict(line.split() for line in (EVIDENCE / "installed-table-hashes.txt").read_text().splitlines()
                           if line and not line.startswith("#"))
    assert set(supplied_tables) == set(old["tables"])
    for name, value in old["tables"].items():
        allowed = WATER_ORDER_ONLY_HASHES if name == "pond_water_reports" else [supplied_tables[name]]
        assert value["hash"] in allowed, (name, value["hash"], supplied_tables[name])

    preamble = """BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '120s';
SET LOCAL search_path = public, extensions;
SET LOCAL check_function_bodies = false;
DO $environment$ BEGIN
 IF current_setting('server_version_num')::integer < 170000 THEN
  RAISE EXCEPTION 'Use a Supabase PostgreSQL 17 project for this release';
 END IF;
 IF to_regclass('auth.users') IS NULL OR to_regclass('storage.objects') IS NULL
   OR to_regprocedure('auth.uid()') IS NULL THEN
  RAISE EXCEPTION 'Run this file in a Supabase project; managed Auth and Storage are required';
 END IF;
END $environment$;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;
"""
    footer = "\nNOTIFY pgrst, 'reload schema';\nCOMMIT;\n"
    security = security_sql(meta, statements)

    upgrade = ["-- BlueTrace: EXISTING PROJECT upgrade, matched to the 17 December 2026 inventory.",
               "-- Run this complete file once in SQL Editor. Safe to run again.",
               "-- Existing farm, pond, cycle, inventory, Auth and Storage records are preserved.",
               preamble, "-- Check known definitions BEFORE changing anything.", inventory_check(target, old),
               policy_preflight(meta),
               "ALTER TABLE public.farmer_report_selections ADD COLUMN IF NOT EXISTS filters jsonb;",
               "ALTER TABLE public.pond_application_entries ALTER COLUMN application_date SET DEFAULT now();"]
    changed_functions = []
    for signature, function in meta["functions"].items():
        if target["functions"][signature] != old["functions"].get(signature):
            upgrade.append(function["definition"] + ";")
            changed_functions.append(signature)
    missing_constraints = []
    for key, constraint in meta["constraints"].items():
        if key not in previous["constraints"]:
            missing_constraints.append(key)
            table, name = constraint["table"], constraint["name"]
            upgrade.append(f"""DO $constraint$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid={literal('public.' + table)}::regclass AND conname={literal(name)}) THEN
  ALTER TABLE public.{identifier(table)} ADD CONSTRAINT {identifier(name)} {constraint['definition']};
 END IF;
END $constraint$;""")
        elif (key == "inventory_products.store_feed_identity" and
              previous["constraints"][key]["definition"] == OLD_FEED_RULE):
            # This manual SQL drift was confirmed by the user's detail report.
            # The guarded replacement below also accepts an already-current rule.
            pass
        elif constraint != previous["constraints"][key]:
            raise ValueError(f"Unplanned constraint change: {key}")
    upgrade.append(feed_rule_sql(meta))
    for name, definition in meta["indexes"].items():
        if name not in previous["indexes"] and not name.endswith("_key"):
            # Constraint-backed indexes are created with their constraints.
            upgrade.append(definition.replace("CREATE INDEX ", "CREATE INDEX IF NOT EXISTS ", 1) + ";")
    changed_triggers = []
    for key, trigger in meta["triggers"].items():
        if trigger != previous["triggers"].get(key):
            changed_triggers.append(key)
            upgrade += [f"DROP TRIGGER IF EXISTS {identifier(trigger['name'])} ON {identifier(trigger['schema'])}.{identifier(trigger['table'])};",
                        trigger["definition"] + ";"]
    upgrade += [security, "-- Verify the complete known table/function/trigger catalog before commit.",
                inventory_check(target), footer,
                "SELECT 'SUCCESS: BlueTrace database upgrade complete. Existing data preserved.' AS status;"]
    UPGRADE.write_text("\n".join(upgrade) + "\n")

    fresh = ["-- BlueTrace: FRESH SUPABASE PROJECT ONLY. Do not use this on your current project.",
             "-- Final schema plus required configuration; no demo users, farms or purchases.",
             preamble, """DO $empty$ BEGIN
 IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public' AND c.relkind IN ('r','p','v','m','S'))
   OR EXISTS (SELECT 1 FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace
     WHERE n.nspname='public' AND t.typtype='e') THEN
  RAISE EXCEPTION 'Fresh setup requires an empty application schema. Use the current-project upgrade for an existing BlueTrace project.';
 END IF;
 IF EXISTS (SELECT 1 FROM auth.users) THEN
  RAISE EXCEPTION 'Fresh setup requires a new project without Auth users. Existing accounts require a separate planned import.';
 END IF;
END $empty$;
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
DO $postgis$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace
   WHERE e.extname='postgis' AND n.nspname='extensions') THEN
  RAISE EXCEPTION 'PostGIS must be installed in the extensions schema';
 END IF;
END $postgis$;"""]
    for statement in statements:
        if statement.startswith(("SET ", "SELECT pg_catalog.set_config", "CREATE SCHEMA public", "GRANT ", "REVOKE ")):
            continue
        # The plain Postgres migration fixture initially installs pgcrypto in
        # public. Supabase keeps it in extensions; only this parsed table
        # default depends on that namespace (no application function body does).
        fresh.append(statement.replace("public.gen_random_bytes(", "extensions.gen_random_bytes("))
    data_dump = reference.dump("--data-only", "--column-inserts", *["--table=public." + t for t in CONFIG_TABLES])
    fresh.extend(s for s in split_sql(data_dump) if s.startswith("INSERT INTO public."))
    safe_catalog = (ROOT / "supabase/seed.sql").read_text().split("insert into public.feed_products")[0]
    fresh.append(safe_catalog)
    buckets = reference.json("select jsonb_agg(to_jsonb(b) order by id) from storage.buckets b;")
    for bucket in buckets:
        fresh.append("INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types) VALUES (" +
                     ",".join([literal(bucket["id"]), literal(bucket["name"]), "false",
                               str(bucket["file_size_limit"]), "ARRAY[" + ",".join(map(literal, bucket["allowed_mime_types"])) + "]"]) +
                     ") ON CONFLICT (id) DO UPDATE SET public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;")
    fresh.append(meta["triggers"]["auth.users.on_auth_user_created"]["definition"] + ";")
    fresh += [security, inventory_check(target), footer,
              "SELECT 'SUCCESS: BlueTrace fresh database setup complete.' AS status;"]
    FRESH.write_text("\n".join(fresh) + "\n")
    build_report = {
        "source_migrations": {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                              for p in sorted((ROOT / "supabase/migrations").glob("*.sql"))},
        "installed_gaps": sorted(GAPS), "installed_function_hashes_matched": matches,
        "installed_table_shapes_matched": len(supplied_tables),
        "water_column_order_only_hashes": WATER_ORDER_ONLY_HASHES,
        "supplied_hash_not_well_formed": unavailable,
        "changed_functions": changed_functions, "changed_triggers": changed_triggers,
        "added_constraints": missing_constraints, "configuration_tables": CONFIG_TABLES,
        "guarded_constraint_repairs": ["inventory_products.store_feed_identity"],
        "files": {p.name: {"bytes": p.stat().st_size, "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
                  for p in [UPGRADE, FRESH]},
    }
    (EVIDENCE / "build.json").write_text(json.dumps(build_report, indent=2) + "\n")
    print(json.dumps({"functions_updated_or_added": len(changed_functions),
                      "triggers_updated_or_added": len(changed_triggers),
                      "files": build_report["files"]}, indent=2), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--container", required=True, help="Isolated local Docker test container")
    parser.add_argument("--reference", default="consolidation_reference")
    parser.add_argument("--installed", default="consolidation_installed")
    args = parser.parse_args()
    build(Database(args.container, args.reference), Database(args.container, args.installed))
