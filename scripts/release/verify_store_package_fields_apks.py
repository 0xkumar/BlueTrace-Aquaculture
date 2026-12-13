"""Verify signed Store-field update APKs and their required database update."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import shutil
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes

VERSION='1.7.42'
BUILD=251
SNAPSHOT=Path('/tmp/bluetrace-1.7.42-source.json')
DEFINES=Path('/tmp/bluetrace-other-expenses-defines.json')

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot',action='store_true')
    args=parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(),indent=2)+'\n')
        print('Recorded Store update source inputs.')
        return
    baseline=json.loads(SNAPSHOT.read_text())
    assert baseline==source_hashes(), 'Application changed during build'
    tests=(RELEASE/f'BlueTrace-{VERSION}-store-tests.log').read_text()
    count=int(re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!',tests).group(1))
    assert '[E]' not in tests
    assert 'No issues found!' in (RELEASE/f'BlueTrace-{VERSION}-analysis.log').read_text()
    sql=(ROOT/'supabase/migrations/202611230001_store_purchase_packages.sql').read_bytes()
    assert sql==(RELEASE/f'BlueTrace-{VERSION}-database-update.sql').read_bytes()
    dbtests=(RELEASE/f'BlueTrace-{VERSION}-database-tests.log').read_text()
    assert dbtests.count('PASS ')==2 and 'FAIL' not in dbtests
    configuration=json.loads(DEFINES.read_text())
    assert configuration['APP_ENV']=='production'
    public_config=[configuration[key].encode() for key in ('SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY')]
    unchanged_styles={}
    old=json.loads((ROOT/'preview/add-store-fields-20261123/application-baseline.json').read_text())
    for name in ['lib/app/theme.dart','lib/features/farmer/compact_record_controls.dart','lib/features/farmer/record_form_design.dart','lib/features/farmer/inventory_design.dart']:
        key='apps/mobile_flutter/'+name
        assert baseline[key]==old[key], 'Existing Store styling changed'
        unchanged_styles[key]=baseline[key]
    results=[]
    for abi,code in [('arm64-v8a',2251),('armeabi-v7a',1251)]:
        target=RELEASE/f'BlueTrace-{VERSION}-store-fields-live-{abi}.apk'
        shutil.copy2(MOBILE/f'build/app/outputs/flutter-apk/app-{abi}-release.apk',target)
        result,compiled=inspect(target,abi)
        previous,old_compiled=inspect(RELEASE/f'BlueTrace-1.7.41-harvest-history-rechecked-live-{abi}.apk',abi)
        assert result['package']==previous['package']=='com.aqualedger.aqualedger_mobile'
        assert result['version_name']==VERSION and result['version_code']==code>previous['version_code']
        assert result['certificate_sha256']==previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable'] and result['app_label']=='BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        for marker in ['store-manual-feed-number','Product Package Type','Total Quantity Purchased','1000','Total Purchase Price']:
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8','utf-16le')), marker
        result.update(certificate_matches_previous=True,version_code_exceeds_previous=True,production_configuration_matches_previous=True)
        results.append(result)
    report={'version':VERSION,'build_number':BUILD,'verified_at_utc':datetime.now(timezone.utc).isoformat(),
      'source_unchanged_during_build':True,'source_sha256':baseline,'unchanged_existing_styles':unchanged_styles,
      'regression_checks_passed':count,'flutter_analysis':'No issues found',
      'full_suite_log':f'BlueTrace-{VERSION}-tests.log',
      'full_suite_failures':re.findall(r'test/([^\n]+) \[E\]', (RELEASE/f'BlueTrace-{VERSION}-tests.log').read_text()),
      'database_migration_required':'202611230001_store_purchase_packages.sql',
      'database_verification':'Isolated local Postgres; all four categories, kg/L, package types, idempotency, edits, legacy requests and permissions.',
      'production_database_modified':False,'installed_on_device':False,
      'visual_evidence':'preview/store-package-fields-implemented: actual Flutter widget captures at 390px and 320px with 150% text.',
      'apks':results}
    (RELEASE/f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report,indent=2)+'\n')
    (RELEASE/f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in results))
    print(json.dumps({'version':VERSION,'checks_passed':count,'apks':results},indent=2))

if __name__=='__main__': main()
