"""Build purpose-based forward upgrades from the verified final schema.

The generated migrations preserve business records and never replay historical
backfills. The SQL Editor copies are byte-for-byte identical to the migrations.
No backend URL or hosted connection is accepted.
"""
import hashlib
import json
from pathlib import Path
import re

from consolidate_database import ROOT, identifier, literal, policy_preflight, policy_sql

DESTINATION = ROOT / 'release/BlueTrace-pending-updates-2026-12-18'
MODULES = [
 ('01-pond-access-and-validation.sql', '202612180002_pond_access_validation_upgrade.sql', 'Pond access and validation'),
 ('02-application-timestamps.sql', '202612180003_application_timestamps_upgrade.sql', 'Application timestamps'),
 ('03-saved-report-filters.sql', '202612180004_saved_report_filters_upgrade.sql', 'Saved Report filters'),
 ('04-store-purchase-dates.sql', '202612180005_store_purchase_dates_upgrade.sql', 'Store purchase dates'),
 ('05-feed-bag-weights.sql', '202612180006_feed_bag_weights_upgrade.sql', 'Feed bag weights'),
 ('06-api-permissions.sql', '202612180007_api_permissions_upgrade.sql', 'API permissions'),
]
OLD_FEED_RULE = "CHECK (category <> 'Feed'::text OR brand IS NOT NULL AND (feed_number IS NOT NULL OR NULLIF(btrim(feed_code), ''::text) IS NOT NULL) AND unit = 'kg'::text AND (package_weight = ANY (ARRAY[10::numeric, 15::numeric, 20::numeric, 25::numeric])))"


def body_hash(function):
    match = re.search(r'AS (\$[^$]*\$)([\s\S]*)\1', function['definition'])
    assert match, function['identity']
    return hashlib.md5(match.group(2).encode()).hexdigest()


def function_guard(meta, previous, names, current_only=False):
    checks = {}
    for name in names:
        current = meta['functions'][name]
        allowed = [body_hash(current)]
        if not current_only:
            allowed.append(body_hash(previous['functions'][name]) if name in previous['functions'] else None)
        checks[current['identity']] = list(dict.fromkeys(allowed))
    return """DO $functions$
DECLARE item record; found_oid oid; actual text;
BEGIN
 FOR item IN SELECT key,value FROM jsonb_each(PAYLOAD) LOOP
  found_oid:=to_regprocedure('public.'||item.key);
  SELECT md5(prosrc) INTO actual FROM pg_proc WHERE oid=found_oid;
  IF NOT item.value @> jsonb_build_array(actual) THEN
   RAISE EXCEPTION 'Unexpected function version: %. Apply files 01 through 06 in order; retain this error if it persists.',item.key;
  END IF;
 END LOOP;
END $functions$;""".replace('PAYLOAD', literal(json.dumps(checks,separators=(',',':'))) + '::jsonb')


def function_sql(meta, names):
    parts = []
    for name in sorted(names):
        function = meta['functions'][name]
        parts.append(function['definition'] + ';')
        parts.append(f"REVOKE ALL ON FUNCTION public.{function['identity']} FROM PUBLIC,anon,authenticated;")
        for role, granted in function['grants'].items():
            if granted:
                parts.append(f"GRANT EXECUTE ON FUNCTION public.{function['identity']} TO {role};")
    return '\n'.join(parts)


def constraint_sql(constraint):
    relation = 'public.' + identifier(constraint['table'])
    return f"""DO $constraint$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
  WHERE conrelid={literal('public.'+constraint['table'])}::regclass AND conname={literal(constraint['name'])};
 IF present IS NULL THEN
  ALTER TABLE {relation} ADD CONSTRAINT {identifier(constraint['name'])} {constraint['definition']};
 ELSIF present<>{literal(constraint['definition'])} THEN
  RAISE EXCEPTION 'Unexpected constraint version: {constraint['table']}.{constraint['name']}. No changes in this file were committed.';
 END IF;
END $constraint$;"""


def trigger_sql(meta, previous, keys):
    parts = []
    for key in sorted(keys):
        trigger = meta['triggers'][key]
        allowed = [trigger['definition'], None]
        if key in previous['triggers']:
            allowed.append(previous['triggers'][key]['definition'])
        parts.append(f"""DO $trigger$
DECLARE present text;
BEGIN
 SELECT pg_get_triggerdef(t.oid) INTO present FROM pg_trigger t
 WHERE t.tgrelid={literal(trigger['schema']+'.'+trigger['table'])}::regclass AND t.tgname={literal(trigger['name'])} AND NOT t.tgisinternal;
 IF NOT {literal(json.dumps(allowed,separators=(',',':')))}::jsonb @> jsonb_build_array(present) THEN
  RAISE EXCEPTION 'Unexpected trigger version: {key}. No changes in this file were committed.';
 END IF;
END $trigger$;
DROP TRIGGER IF EXISTS {identifier(trigger['name'])} ON {identifier(trigger['schema'])}.{identifier(trigger['table'])};
{trigger['definition']};""")
    return '\n'.join(parts)


def api_permissions(meta):
    parts = [policy_preflight(meta)]
    # Requiring final function versions catches a skipped prerequisite without
    # rewriting bodies in a permission-only update.
    parts.append(function_guard(meta, {}, sorted(meta['functions']), current_only=True))
    for name, table in sorted(meta['tables'].items()):
        relation = 'public.'+identifier(name)
        columns = ','.join(map(identifier,table['columns']))
        parts += [f'REVOKE ALL ON TABLE {relation} FROM PUBLIC,anon,authenticated;',
                  f'REVOKE ALL ({columns}) ON TABLE {relation} FROM PUBLIC,anon,authenticated;']
        for role in ('anon','authenticated'):
            for privilege in ('SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'):
                if meta['table_grants'][name+'/'+role+'/'+privilege]:
                    parts.append(f'GRANT {privilege} ON TABLE {relation} TO {role};')
            for privilege in ('SELECT','INSERT','UPDATE','REFERENCES'):
                if meta['table_grants'][name+'/'+role+'/'+privilege]:
                    continue
                allowed = [c for c in table['columns'] if meta['column_grants'][name+'/'+c+'/'+role+'/'+privilege]]
                if allowed:
                    parts.append(f"GRANT {privilege} ({','.join(map(identifier,allowed))}) ON TABLE {relation} TO {role};")
    for function in meta['functions'].values():
        parts.append(f"REVOKE ALL ON FUNCTION public.{function['identity']} FROM PUBLIC,anon,authenticated;")
        for role, granted in function['grants'].items():
            if granted:
                parts.append(f"GRANT EXECUTE ON FUNCTION public.{function['identity']} TO {role};")
    return '\n'.join(parts)


def feed_rule_sql(meta):
    final = meta['constraints']['inventory_products.store_feed_identity']['definition']
    return f"""-- Replace only the two verified versions of this rule. Keep stock, costs,
-- receipts and product definitions intact; invalid existing data rolls back.
DO $feed_rule$
DECLARE present text;
BEGIN
 SELECT pg_get_constraintdef(oid,true) INTO present FROM pg_constraint
 WHERE conrelid='public.inventory_products'::regclass AND conname='store_feed_identity';
 IF present IS DISTINCT FROM {literal(final)} AND present IS DISTINCT FROM {literal(OLD_FEED_RULE)} THEN
  RAISE EXCEPTION 'Unexpected Feed bag-weight rule. No changes were made.';
 END IF;
 IF present={literal(OLD_FEED_RULE)} THEN
  ALTER TABLE public.inventory_products DROP CONSTRAINT store_feed_identity;
  ALTER TABLE public.inventory_products ADD CONSTRAINT store_feed_identity {final};
 END IF;
END $feed_rule$;"""


def build_modules(meta, previous):
    DESTINATION.mkdir(exist_ok=True)
    all_changed = {name for name in meta['functions'] if name not in previous['functions'] or
                   meta['functions'][name]['definition'] != previous['functions'][name]['definition']}
    by_name = {name.split('(')[0]:name for name in meta['functions']}
    groups = [
        ['keep_record_pond','has_app_data_access','validate_farm_timezone','can_write_pond','is_farm_member',
         'can_access_pond','validate_farm_pond_assignment','close_pond_cycle','start_quick_cycle',
         'can_view_pond_financials','recalculate_pond_metrics','claim_farm_invitation','record_pond_stocking'],
        ['set_pond_application_recorded_at'],
        ['save_farmer_report_selection_with_filters'],
        ['guard_store_purchase_usage_date','store_receipt_purchase_date','redate_inventory_usage','resize_inventory_usage'],
    ]
    groups = [[by_name[n] for n in group] for group in groups]
    assert set().union(*map(set,groups)) == {n for n in all_changed if n.split('(')[0] not in
        ('capture_pond_activity','guard_reset_workspace_write','reset_farm_data','prevent_duplicate_pond_identity')}
    trigger_groups = [
      ['public.farms.validate_farm_timezone','public.count_samples.keep_record_pond',
       'public.pond_feed_day_details.keep_record_pond','public.farm_member_pond_access.validate_farm_pond_assignment'],
      ['public.pond_application_entries.require_stocking_for_application','public.pond_application_entries.set_pond_application_recorded_at'],
      [], ['public.inventory_usage.zz_store_usage_purchase_date','public.inventory_receipts.zz_store_receipt_purchase_date',
           'public.inventory_allocations.zz_store_allocation_purchase_date']]
    constraint_keys = sorted(k for k in meta['constraints'] if k not in previous['constraints'] and
                             k != 'farmer_report_selections.farmer_report_filters_object')
    assert len(constraint_keys)==6, constraint_keys
    changed_policies = [k for k in meta['policies'] if meta['policies'][k] != previous['policies'].get(k)]
    assert len(changed_policies)==4, changed_policies
    bodies = []
    for index in range(4):
        pieces = [function_guard(meta,previous,groups[index])]
        if index==2:
            pieces.append('ALTER TABLE public.farmer_report_selections ADD COLUMN IF NOT EXISTS filters jsonb;')
        if index==1:
            pieces += ['-- Server time applies to new records; historical timestamps are preserved.',
                       'ALTER TABLE public.pond_application_entries ALTER COLUMN application_date SET DEFAULT now();']
        pieces += [function_sql(meta,groups[index]),trigger_sql(meta,previous,trigger_groups[index])]
        if index==0:
            pieces += [constraint_sql(meta['constraints'][k]) for k in constraint_keys]
            pieces += [policy_sql(meta['policies'][k]) for k in changed_policies]
        if index==2:
            pieces.append(constraint_sql(meta['constraints']['farmer_report_selections.farmer_report_filters_object']))
        bodies.append('\n\n'.join(pieces))
    bodies += [feed_rule_sql(meta),api_permissions(meta)]
    for index, ((release_name,migration_name,label),body) in enumerate(zip(MODULES,bodies),1):
        latest = ['prevent_duplicate_pond_identity()','capture_pond_activity()',
                  'guard_reset_workspace_write()',
                  'reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)']
        preflight = function_guard(meta,{},latest,current_only=True)
        source = f'''-- BlueTrace pending update {index:02d}/06: {label}.
-- Existing project only: run files 01 through 06 in order. Safe to reapply.
-- Changes database definitions/permissions only. No business rows are reset,
-- deleted, merged or rewritten; Auth accounts and other farms are preserved.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='120s';
SET LOCAL search_path=public,extensions;
DO $serialize$ BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('bluetrace:database-consolidation:2026-12-18',0));
END $serialize$;
-- Retain the already-installed pond identity and reset protections.
{preflight}

{body}

NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'SUCCESS {index:02d}/06: {label} updated. Existing records preserved.' AS result;
'''
        (ROOT/'supabase/migrations'/migration_name).write_text(source)
        (DESTINATION/release_name).write_text(source)
    manifest = ''.join(hashlib.sha256((DESTINATION/name).read_bytes()).hexdigest()+'  '+name+'\n'
                       for name,_,_ in MODULES)
    (DESTINATION/'SHA256SUMS').write_text(manifest)
    return [DESTINATION/name for name,_,_ in MODULES]


if __name__=='__main__':
    evidence=ROOT/'release/database-consolidation-20261217'
    paths=build_modules(json.loads((evidence/'canonical-catalog.json').read_text()),
                        json.loads((evidence/'installed-catalog.json').read_text()))
    for p in paths: print(str(p.relative_to(ROOT)),p.stat().st_size,'bytes')
