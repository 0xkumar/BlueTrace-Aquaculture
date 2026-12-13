"""Package and verify the Clean Statement and Store purchase-date APK update."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import subprocess

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.7', 316
STEM = f'BlueTrace-{VERSION}'
MIGRATION = ROOT / 'supabase/migrations/202612120003_store_purchase_usage_dates.sql'


def bundle():
    prior = (RELEASE / 'BlueTrace-1.8.6-database-update.sql').read_text()
    sql = '\n'.join(line for part in [prior, MIGRATION.read_text()]
                    for line in part.splitlines()
                    if line.strip().lower() not in {'begin;', 'commit;'})
    return ('-- BlueTrace 1.8.7 incremental database update\n'
            '-- Includes 1.8.5/1.8.6 nursery and monthly-report updates.\n'
            '-- Requires the existing database schema through BlueTrace 1.8.4.\n'
            'begin;\n' + sql + '\ncommit;\n')


def snapshot():
    save(RELEASE / f'{STEM}-source-snapshot.json', inputs())
    save(RELEASE / f'{STEM}-test-source-snapshot.json', hashes((MOBILE / 'test').rglob('*')))
    save(RELEASE / f'{STEM}-database-source-snapshot.json',
         hashes((ROOT / 'supabase/migrations').glob('*.sql')))
    (RELEASE / f'{STEM}-database-update.sql').write_text(bundle())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        snapshot()
        print(f'Recorded exact build inputs and database update for {VERSION}.')
        return

    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == source, 'Application inputs changed during APK build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert hashes((ROOT / 'supabase/migrations').glob('*.sql')) == json.loads(
        (RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    update = RELEASE / f'{STEM}-database-update.sql'
    assert update.read_text() == bundle(), 'SQL update differs from tested migration'
    previous = json.loads((RELEASE / 'BlueTrace-1.8.6-build-verification.json').read_text())
    changed = sorted(path for path in set(source) | set(previous['source_sha256'])
                     if source.get(path) != previous['source_sha256'].get(path))
    assert source['apps/mobile_flutter/pubspec.lock'] == previous['source_sha256'][
        'apps/mobile_flutter/pubspec.lock'], 'Unexpected dependency changes'
    checks = passing_tests(RELEASE / f'{STEM}-tests.log')
    history_checks = passing_tests(RELEASE / f'{STEM}-history-tests.log')
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in database_log and 'PASS' in database_log
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config.get('APP_ENV') == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-clean-statement-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        old_apk = next(a for a in previous['apks'] if a['abi'] == abi)
        old_meta, old_compiled = inspect(RELEASE / old_apk['file'], abi)
        assert meta['package'] == old_meta['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old_meta['version_code']
        assert meta['certificate_sha256'] == old_meta['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable']
        assert meta['app_label'] == 'BlueTrace' and compiled != old_compiled
        assert all(config[key].encode() in compiled and config[key].encode() in old_compiled
                   for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
        for marker in ['Recorded cost', 'store-month-statement', 'Create Pond', 'Delete treatment',
                       'insufficient Store stock purchased on or before']:
            assert any(marker.encode(encoding) in compiled
                       for encoding in ['utf-8', 'utf-16le']), marker
        permissions = lambda path: sorted(line for line in subprocess.check_output(
            [str(SDK / 'aapt2'), 'dump', 'permissions', str(path)], text=True).splitlines()
            if line.startswith('uses-permission'))
        assert permissions(target) == permissions(RELEASE / old_apk['file'])
        meta.update(certificate_matches_previous=True,
                    production_configuration_matches_previous=True, permissions_unchanged=True)
        apks.append(meta)
    assert inputs() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': source, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True, 'focused_tests': checks,
        'history_form_tests': history_checks,
        'flutter_analysis': 'No issues found', 'database_checks': database_log.splitlines(),
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'additional_database_migration_required': True, 'production_database_modified': False,
        'dependencies_unchanged': True, 'permissions_unchanged': True,
        'physical_device_installation_tested': False, 'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks) +
        f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Clean Statement and dated Store usage\n\n'
        f'Apply {update.name} to the existing Supabase database before installing.\n'
        'This update has NOT been applied to production here. It includes the prior nursery and monthly reporting updates.\n'
        'Install ARM64 for most current phones; ARMv7 is available for older 32-bit phones.\n'
        'Both APKs retain the existing package, signing certificate and production backend.\n\n'
        'Pond consumption uses the approved compact Clean Statement with a month dropdown beside its heading.\n'
        'The How totals are calculated link is omitted. Financial-access and unpriced-cost caveats remain explicit.\n'
        'Saved Feed and Treatment cards use the same overflow action menu as Expenses for Edit and Delete.\n'
        'Your Ponds menu now says Create Pond.\n'
        'Pond usage cannot consume Store purchases dated later than the selected usage day.\n'
        'The APK prechecks backdated product selections; the database update enforces dated stock allocation transactionally.\n\n'
        f"{checks['passed']} focused Flutter checks and {history_checks['passed']} additional history/form checks passed; Flutter analysis is clean.\n"
        'Database checks ran in isolated local PostgreSQL. Physical device installation was not tested.\n')
    print(json.dumps({'version': VERSION,
                      'flutter_checks': checks['passed'] + history_checks['passed'],
                      'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
