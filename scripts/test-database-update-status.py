"""Build and verify a metadata-only installed-update report in a local database.

No hosted connection or backend URL is accepted. The saved report SQL can then
be run manually in Supabase to verify the actual installed application schema.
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
sys.path.insert(0, str(ROOT / 'scripts/release'))
from consolidate_database import Database, FRESH, command, literal
sys.path.insert(0, str(ROOT / 'scripts'))
from importlib import import_module
verification = import_module('test-database-consolidation')

OUTPUT = ROOT / 'release/BlueTrace-installed-updates-check-read-only.sql'
CATALOG = (ROOT / 'scripts/release/database_status_catalog.sql').read_text()
FEATURES = {
 'Pond identity protection': [('functions','prevent_duplicate_pond_identity()'),('triggers','public.ponds'),('indexes','ponds')],
 'Pond Activity reset repair': [('functions','reset_farm_data(p_request uuid, p_farm uuid, p_confirmation text)'),
  ('functions','capture_pond_activity()'),('functions','guard_reset_workspace_write()')],
 'Pond access and data validation': [('functions','has_app_data_access()'),('functions','can_write_pond(p_pond uuid)'),
  ('functions','is_farm_member(p_farm uuid)'),('functions','can_access_pond(p_pond uuid)'),
  ('functions','keep_record_pond()'),('functions','validate_farm_timezone()'),
  ('functions','validate_farm_pond_assignment()'),('constraints','count_samples'),('triggers','public.farms')],
 'Application recording timestamps': [('functions','set_pond_application_recorded_at()'),('triggers','public.pond_application_entries')],
 'Saved Report filters': [('tables','farmer_report_selections'),('constraints','farmer_report_selections'),
  ('functions','save_farmer_report_selection_with_filters(p_farm uuid, p_name text, p_cycle_ids uuid[], p_filters jsonb, p_id uuid)')],
 'Store purchase-date safeguards': [('functions','guard_store_purchase_usage_date()'),
  ('functions','store_receipt_purchase_date(p_receipt uuid)'),('triggers','public.inventory_allocations'),
  ('triggers','public.inventory_usage'),('triggers','public.inventory_receipts')],
}


def build(database):
    query = CATALOG[:CATALOG.rindex('select section,name,hash from fingerprints;')]
    rows = database.json('set search_path=public,extensions;\n' + query +
                         'select jsonb_agg(to_jsonb(f) order by section,name) from fingerprints f;')
    expected = {}
    for row in rows:
        expected.setdefault(row['section'], {})[row['name']] = row['hash']
    for objects in FEATURES.values():
        for section, name in objects:
            assert name in expected[section], (section,name,list(expected[section])[:12],
                [n for n in expected[section] if n.startswith(name.split('(')[0])])
    requirements = {label:[{'section':section,'name':name} for section,name in objects]
                    for label,objects in FEATURES.items()}
    source = '''-- BlueTrace installed-update audit; schema target: 18 December 2026 reset repair.
-- READ ONLY: no app records are read and no database objects/data are changed.
-- Compares final definitions and API permissions, not SQL Editor saved tabs.
-- Run the complete file, then copy its single diagnostic result.
begin isolation level repeatable read read only;
set local statement_timeout='30s';
set local search_path=public,extensions;
'''
    source += query + ', expected_payload as (select ' + literal(json.dumps(expected,separators=(',',':'))) + '''::jsonb data),
expected as (
 select section.key section,item.key name,item.value#>>'{}' expected_hash
 from expected_payload cross join lateral jsonb_each(data) section
 cross join lateral jsonb_each(section.value) item
), compared as (
 select e.section,e.name,case when a.name is null then 'MISSING'
  when a.hash<>e.expected_hash then 'DIFFERENT' else 'CURRENT' end status
 from expected e left join fingerprints a using(section,name)
), section_summary as (
 select section,count(*) checked,count(*) filter(where status='CURRENT') current,
  count(*) filter(where status='MISSING') missing,count(*) filter(where status='DIFFERENT') different
 from compared group by section
), features as (select ''' + literal(json.dumps(requirements,separators=(',',':'))) + '''::jsonb data),
feature_summary as (
 select feature.key name,case when bool_and(c.status='CURRENT') then 'CURRENT' else 'NEEDS_REVIEW' end status
 from features cross join lateral jsonb_each(data) feature
 cross join lateral jsonb_array_elements(feature.value) required
 left join compared c on c.section=required->>'section' and c.name=required->>'name'
 group by feature.key
)
select jsonb_build_object(
 'report_version',2,'schema_target','2026-12-18 with Pond Activity reset repair',
 'checked_at_utc',timezone('UTC',current_timestamp),'database_version',current_setting('server_version'),
 'read_only',true,
 'overall_status',case when exists(select 1 from compared where status<>'CURRENT') then 'REVIEW_REQUIRED' else 'ALL_EXPECTED_OBJECTS_CURRENT' end,
 'features',(select jsonb_object_agg(name,status) from feature_summary),
 'summary',(select jsonb_object_agg(section,to_jsonb(s)-'section') from section_summary s),
 'differences',coalesce((select jsonb_agg(to_jsonb(c) order by section,name) from compared c where status<>'CURRENT'),'[]'::jsonb),
 'additional_objects',coalesce((select jsonb_agg(jsonb_build_object('section',a.section,'name',a.name) order by a.section,a.name)
  from fingerprints a left join expected e using(section,name) where e.name is null),'[]'::jsonb),
 'extensions',coalesce((select jsonb_object_agg(e.extname,jsonb_build_object('schema',n.nspname,'version',e.extversion))
  from pg_extension e join pg_namespace n on n.oid=e.extnamespace),'{}'::jsonb),
 'migration_history_table_present',to_regclass('supabase_migrations.schema_migrations') is not null
) diagnostic;
commit;
'''
    OUTPUT.write_text(source)
    return expected


def main():
    evidence = ROOT / 'release/database-update-status-20261218'
    evidence.mkdir(exist_ok=True)
    report = {'started_at_utc':datetime.now(timezone.utc).isoformat(),'live_database_modified':False,'checks':[]}
    container = f'bluetrace-status-{os.getpid()}'

    def record(label):
        report['checks'].append(label)
        print('PASS: '+label,flush=True)

    def create(name, template='template0'):
        command(['docker','exec',container,'createdb','-U','postgres','-T',template,name])
        return Database(container,name)

    def audit(database):
        return database.json(OUTPUT.read_text())

    try:
        command(['docker','run','--pull=never','--rm','-d','--network','none','--name',container,
                 '-e','POSTGRES_PASSWORD=local-status-only','postgis/postgis:17-3.5'])
        for _ in range(30):
            result=subprocess.run(['docker','exec',container,'pg_isready','-h','127.0.0.1','-U','postgres'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            if result.returncode==0: break
            time.sleep(1)
        else: raise RuntimeError('Local database did not become ready')
        base=create('status_current')
        verification.bootstrap(base,create_roles=True,managed_defaults=True)
        base.sql(FRESH.read_text())
        expected=build(base)
        before=verification.snapshot(base)
        result=audit(base)
        assert result['overall_status']=='ALL_EXPECTED_OBJECTS_CURRENT',result
        assert all(s=='CURRENT' for s in result['features'].values()),result
        assert before==verification.snapshot(base)
        record('Current schema reports every expected definition and permission current; no rows change')
        (evidence/'current-schema.json').write_text(json.dumps(result,indent=2)+'\n')

        pending=create('status_partial',base.name)
        previous=json.loads((ROOT/'release/database-consolidation-20261217/installed-catalog.json').read_text())
        target=json.loads((ROOT/'release/database-consolidation-20261217/canonical-catalog.json').read_text())
        differences=json.loads((ROOT/'release/database-consolidation-20261217/build.json').read_text())
        for trigger in differences['changed_triggers']:
            info=target['triggers'][trigger]
            pending.sql('drop trigger if exists "'+info['name']+'" on "'+info['schema']+'"."'+info['table']+'";')
            if trigger in previous['triggers']: pending.sql(previous['triggers'][trigger]['definition']+';')
        for name in differences['changed_functions']:
            if name in previous['functions']: pending.sql(previous['functions'][name]['definition']+';')
            else: pending.sql('drop function if exists public.'+target['functions'][name]['identity']+' cascade;')
        for constraint in differences['added_constraints']:
            info=target['constraints'][constraint]
            pending.sql('alter table public."'+info['table']+'" drop constraint if exists "'+info['name']+'";')
        pending.sql('alter table public.farmer_report_selections drop column filters;')
        pending.sql((ROOT/'supabase/migrations/202612170001_persistent_pond_identity.sql').read_text())
        pending.sql((ROOT/'supabase/migrations/202612180001_pond_activity_farm_reset.sql').read_text())
        before=verification.snapshot(pending)
        result=audit(pending)
        assert result['features']['Pond identity protection']=='CURRENT',result
        assert result['features']['Pond Activity reset repair']=='CURRENT',result
        for label in list(FEATURES)[2:]: assert result['features'][label]=='NEEDS_REVIEW',(label,result)
        assert before==verification.snapshot(pending)
        record('Partial installation correctly reports the two focused repairs current and the four earlier gaps needing review')
        (evidence/'partial-installation.json').write_text(json.dumps(result,indent=2)+'\n')

        drift=create('status_drift',base.name)
        drift.sql('grant update on public.ponds to anon; create policy status_unexpected_policy on public.ponds for select to authenticated using(true);')
        result=audit(drift)
        assert any(c['section']=='tables' and c['name']=='ponds' for c in result['differences']),result
        assert any(c['section']=='policies' and c['name']=='public.ponds' for c in result['differences']),result
        record('Unexpected effective grants and additional policies on app tables are detected')
        before=verification.snapshot(base)
        base.sql("create function public.rls_auto_enable() returns event_trigger language plpgsql as $$begin null; end$$;")
        result=audit(base)
        assert result['overall_status']=='ALL_EXPECTED_OBJECTS_CURRENT',result
        assert any(c['name']=='rls_auto_enable()' for c in result['additional_objects']),result
        assert before==verification.snapshot(base)
        record('An extra platform helper is listed separately without being mislabeled a missing update')
        report['success']=True
        report['checked_groups']={key:len(value) for key,value in expected.items()}
    finally:
        report['finished_at_utc']=datetime.now(timezone.utc).isoformat()
        if OUTPUT.exists(): report['sql_sha256']=hashlib.sha256(OUTPUT.read_bytes()).hexdigest()
        (evidence/'verification.json').write_text(json.dumps(report,indent=2)+'\n')
        subprocess.run(['docker','rm','-f',container],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)


if __name__=='__main__': main()
