"""Verify ordered purpose-based updates against the reported installed schema.

Local, disposable databases only. Schema/permission metadata is reconstructed
from the supplied reports; all business records in tests are synthetic.
"""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import hashlib
import importlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'scripts/release'))
from consolidate_database import Database,FRESH,catalog,command,identifier,literal,policy_sql
from purpose_database_updates import MODULES,DESTINATION,OLD_FEED_RULE
sys.path.insert(0,str(ROOT/'scripts'))
verification=importlib.import_module('test-database-consolidation')


def reconstruct(database,meta,previous,changes,fixture):
    preserved={'capture_pond_activity','guard_reset_workspace_write','reset_farm_data','prevent_duplicate_pond_identity'}
    for key in changes['changed_triggers']:
        if key=='public.ponds.prevent_duplicate_pond_identity': continue
        t=meta['triggers'][key]
        database.sql(f"drop trigger if exists {identifier(t['name'])} on {identifier(t['schema'])}.{identifier(t['table'])};")
        if key in previous['triggers']: database.sql(previous['triggers'][key]['definition']+';')
    for name in changes['changed_functions']:
        if name.split('(')[0] in preserved: continue
        if name in previous['functions']: database.sql(previous['functions'][name]['definition']+';')
        else: database.sql('drop function if exists public.'+meta['functions'][name]['identity']+' cascade;')
    for key in changes['added_constraints']:
        c=meta['constraints'][key]
        database.sql(f"alter table public.{identifier(c['table'])} drop constraint if exists {identifier(c['name'])};")
    database.sql('alter table public.farmer_report_selections drop column filters;')
    database.sql('alter table public.inventory_products drop constraint store_feed_identity; '
                 'alter table public.inventory_products add constraint store_feed_identity '+OLD_FEED_RULE+';')
    for name in fixture['public_execute_functions']:
        database.sql('grant execute on function public.'+meta['functions'][name]['identity']+' to public;')
    tables=sorted({r['table_name'] for r in fixture['table_permissions']})
    for name in tables:
        columns=[c for c in meta['tables'][name]['columns'] if not (name=='farmer_report_selections' and c=='filters')]
        database.sql(f"revoke all on public.{identifier(name)} from public,anon,authenticated; "
                     f"revoke all ({','.join(map(identifier,columns))}) on public.{identifier(name)} from public,anon,authenticated;")
    for row in fixture['table_permissions']:
        relation='public.'+identifier(row['table_name'])
        role=identifier(row['role'])
        if row['table_privileges']:
            database.sql(f"grant {','.join(row['table_privileges'])} on {relation} to {role};")
        for privilege,columns in row['column_only_privileges'].items():
            database.sql(f"grant {privilege} ({','.join(map(identifier,columns))}) on {relation} to {role};")
    for policy in fixture['policies']:
        database.sql(policy_sql({'schema':'public','table':policy['tablename'],'name':policy['policyname'],
                                'roles':policy['roles'],'permissive':policy['permissive'],'command':policy['cmd'],
                                'using':policy['qual'],'check':policy['with_check']}))
    database.sql("create function public.rls_auto_enable() returns event_trigger language plpgsql as $$begin null; end$$;")


def main():
    evidence=ROOT/'release/purpose-updates-verification-20261218'
    evidence.mkdir(exist_ok=True)
    (evidence/'cases').mkdir(exist_ok=True)
    container=f'bluetrace-purpose-{os.getpid()}'
    report={'started_at_utc':datetime.now(timezone.utc).isoformat(),'live_database_modified':False,'checks':[],'cases':[]}
    source_before=verification.current_source_hashes()
    meta=json.loads((ROOT/'release/database-consolidation-20261217/canonical-catalog.json').read_text())
    previous=json.loads((ROOT/'release/database-consolidation-20261217/installed-catalog.json').read_text())
    changes=json.loads((ROOT/'release/database-consolidation-20261217/build.json').read_text())
    fixture=json.loads((ROOT/'supabase/tests/fixtures/reported_schema_20261218.json').read_text())
    audit=(ROOT/'release/BlueTrace-installed-updates-check-read-only.sql').read_text()

    def record(label):
        report['checks'].append(label)
        print('PASS: '+label,flush=True)

    def create(name,template='template0'):
        command(['docker','exec',container,'createdb','-U','postgres','-T',template,name])
        return Database(container,name)

    def apply(database):
        for index,(release,migration,label) in enumerate(MODULES,1):
            path=DESTINATION/release
            assert path.read_bytes()==(ROOT/'supabase/migrations'/migration).read_bytes()
            result=database.sql(path.read_text())
            assert result.strip()==f'SUCCESS {index:02d}/06: {label} updated. Existing records preserved.',result

    try:
        command(['docker','run','--pull=never','--rm','-d','--network','none','--name',container,
                 '-e','POSTGRES_PASSWORD=local-purpose-only','postgis/postgis:17-3.5'])
        for _ in range(30):
            ready=subprocess.run(['docker','exec',container,'pg_isready','-h','127.0.0.1','-U','postgres'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            if ready.returncode==0: break
            time.sleep(1)
        else: raise RuntimeError('Local database not ready')
        reference=create('purpose_reference')
        verification.bootstrap(reference,create_roles=True,managed_defaults=True)
        reference.sql(FRESH.read_text())
        installed=create('purpose_reported',reference.name)
        reconstruct(installed,meta,previous,changes,fixture)
        diagnostic=installed.json(audit)
        assert diagnostic['summary']==fixture['expected_summary'],(diagnostic['summary'],fixture['expected_summary'])
        assert diagnostic['features']==fixture['expected_features']
        (evidence/'reconstructed-report.json').write_text(json.dumps(diagnostic,indent=2)+'\n')
        actual={(r['section'],r['name'],r['status']) for r in diagnostic['differences']}
        expected={(r['section'],r['name'],r['status']) for r in fixture['expected_differences']}
        assert actual==expected,actual.symmetric_difference(expected)
        record('Reconstructed all reported missing/different definitions and permissions exactly, including the old Feed bag rule')

        # A skipped prerequisite must fail before the permission update starts.
        before=catalog(installed)
        verification.assert_failure(installed,(DESTINATION/MODULES[5][0]).read_text(),'Unexpected function version')
        assert before==catalog(installed)
        record('Running permissions first refuses the incomplete schema and commits no changes')

        populated=create('purpose_preserve',installed.name)
        populated.sql((ROOT/'supabase/tests/core_workflows_smoke.sql').read_text().replace('rollback;','commit;'))
        before_rows=verification.snapshot(populated)
        before_schema=catalog(populated)
        # Confirm the app's manual-weight path really fails on the reported rule.
        verification.assert_failure(populated,"""
begin;
select set_config('request.jwt.claim.sub','cf100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.add_store_purchase('ce900000-0000-4000-8000-000000000001','cf200000-0000-4000-8000-000000000001','Feed','Manual 30','Manual 30',2,1,'bags',30,'bags',3000,'2',current_date);
commit;
""",'store_feed_identity')
        assert before_rows==verification.snapshot(populated)
        record('A real 30 kg Feed purchase fails before repair and rolls back completely')
        first=(DESTINATION/MODULES[0][0]).read_text()
        failure=first.replace('\nCOMMIT;',"\nDO $$BEGIN RAISE EXCEPTION 'injected purpose rollback'; END$$;\nCOMMIT;")
        verification.assert_failure(populated,failure,'injected purpose rollback')
        assert before_schema==catalog(populated)
        assert before_rows==verification.snapshot(populated)
        record('A forced failure after function/trigger/policy changes rolls back the entire file and preserves records')
        for _ in range(2):
            apply(populated)
            assert before_rows==verification.snapshot(populated)
            assert populated.json(audit)['overall_status']=='ALL_EXPECTED_OBJECTS_CURRENT'
            verification.check_catalog(reference,populated)
        record('Installing and reapplying all six files preserves every saved row and produces the complete expected schema')
        assert populated.sql("select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='rls_auto_enable';").strip()=='1'
        record('The platform helper is retained; no app UI/source or hosted data is changed')

        clean=create('purpose_repaired',installed.name)
        apply(clean)
        assert clean.json(audit)['overall_status']=='ALL_EXPECTED_OBJECTS_CURRENT'
        verification.check_catalog(reference,clean)
        # The already-current schema also accepts all files without drift.
        apply(reference)
        assert reference.json(audit)['overall_status']=='ALL_EXPECTED_OBJECTS_CURRENT'

        def run_case(pair):
            index,suite=pair
            database=create('purpose_case_'+str(index),clean.name)
            started=time.monotonic()
            try:
                output=database.sql((ROOT/f'supabase/tests/{suite}_smoke.sql').read_text())
                result={'suite':suite,'passed':True}
            except Exception as error:
                output=str(error)
                result={'suite':suite,'passed':False}
            finally:
                command(['docker','exec',container,'dropdb','-U','postgres','--force',database.name])
            (evidence/'cases'/f'{suite}.log').write_text(output)
            result['seconds']=round(time.monotonic()-started,2)
            print(('PASS: ' if result['passed'] else 'FAIL: ')+suite,flush=True)
            return result

        with ThreadPoolExecutor(max_workers=2) as pool:
            report['cases']=list(pool.map(run_case,enumerate(verification.SUITES)))
        assert all(c['passed'] for c in report['cases']),'A workflow regression failed'
        record('All 45 workflow suites pass after the six purpose-based updates, including manual weights, purchase edits, nursery transfers and committed farm reset')
        assert verification.current_source_hashes()==source_before
        report['application_source_unchanged']=True
        report['success']=True
    finally:
        report['finished_at_utc']=datetime.now(timezone.utc).isoformat()
        report['files']={name:hashlib.sha256((DESTINATION/name).read_bytes()).hexdigest() for name,_,_ in MODULES}
        report['passed_suites']=sum(c['passed'] for c in report['cases'])
        report['failed_suites']=sum(not c['passed'] for c in report['cases'])
        (evidence/'verification.json').write_text(json.dumps(report,indent=2)+'\n')
        subprocess.run(['docker','rm','-f',container],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)


if __name__=='__main__':main()
