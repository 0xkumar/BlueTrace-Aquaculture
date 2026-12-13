"""Verify the monthly reporting APKs against the preceding nursery repair."""
from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs
from verify_approved_pond_changes_apks import hashes, save, passing_tests

VERSION, BUILD = '1.8.6', 315
STEM = f'BlueTrace-{VERSION}'


def bundle():
    nursery = (ROOT / 'supabase/migrations/202612120001_nursery_ongoing_store_usage.sql').read_text()
    nursery = '\n'.join(line for line in nursery.split('\n') if line.strip() not in ['begin;', 'commit;'])
    monthly = (ROOT / 'supabase/migrations/202612120002_monthly_pond_consumption.sql').read_text()
    return '-- BlueTrace 1.8.6 incremental database update\n-- Includes the nursery repair; safe to reapply after 1.8.5.\nbegin;\n' + nursery + '\n' + monthly + '\ncommit;\n'


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text()), 'Application changed during build'
    previous = json.loads((RELEASE / 'BlueTrace-1.8.5-build-verification.json').read_text())
    before = previous['source_sha256']
    changed = sorted(k for k in set(source) | set(before) if source.get(k) != before.get(k))
    expected = ['lib/core/data/inventory_repository.dart', 'lib/core/data/store_monthly_consumption_repository.dart',
                'lib/core/domain/store_monthly_consumption.dart', 'pubspec.yaml']
    expected += ['lib/features/farmer/' + f + '.dart' for f in [
        'advanced_feed_editor', 'inline_pond_record_form', 'inventory_screen', 'nursery_shifting_screen',
        'other_expenses_form', 'pond_edit_screen', 'quick_cycle_screen', 'quick_input_screen',
        'seed_screens', 'store_edit_screen', 'store_monthly_consumption_view', 'store_overview_view']]
    assert changed == sorted('apps/mobile_flutter/' + p for p in expected), changed
    assert source['apps/mobile_flutter/pubspec.lock'] == before['apps/mobile_flutter/pubspec.lock']
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    old_database = json.loads((RELEASE / 'BlueTrace-1.8.5-database-source-snapshot.json').read_text())
    assert [k for k in sorted(set(database) | set(old_database)) if database.get(k) != old_database.get(k)] == ['supabase/migrations/202612120002_monthly_pond_consumption.sql']
    sql = RELEASE / f'{STEM}-database-update.sql'
    assert sql.read_text() == bundle()
    test_report = passing_tests(RELEASE / f'{STEM}-tests.log')
    assert test_report['passed'] >= 230
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in database_log and database_log.count('PASS ') == 10
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-monthly-consumption-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        prior = next(a for a in previous['apks'] if a['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert meta['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old['version_code']
        assert meta['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable'] and meta['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(config[k].encode() in compiled and config[k].encode() in old_compiled for k in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
        for marker in ['get_store_monthly_consumption', 'Monthly pond expenses', 'No recorded pond expenses in this month.', 'Choose a later date for ongoing usage.']:
            assert any(marker.encode(enc) in compiled for enc in ['utf-8', 'utf-16le']), marker
        perms = lambda apk: sorted(p for p in subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines() if p.startswith('uses-permission'))
        assert perms(target) == perms(RELEASE / prior['file'])
        meta.update(certificate_matches_previous=True, permissions_unchanged=True, production_configuration_matches_previous=True)
        apks.append(meta)
    assert inputs() == source
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': source, 'source_unchanged_during_build': True, 'changed_application_inputs': changed,
        'focused_tests': test_report, 'analysis': 'No issues found', 'database_checks': database_log.splitlines(),
        'database_update_file': sql.name, 'database_update_sha256': hashlib.sha256(sql.read_bytes()).hexdigest(),
        'additional_database_migration_required': True, 'production_database_modified': False,
        'dependencies_unchanged': True, 'permissions_unchanged': True,
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{a['sha256']}  {a['file']}\n" for a in apks) + f"{report['database_update_sha256']}  {sql.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        'BlueTrace 1.8.6 - monthly Pond Consumption\n\n'
        f'FIRST apply {sql.name} to the existing Supabase database. This has NOT been applied to production here.\n'
        'The SQL includes the nursery ongoing-usage repair and monthly reporting. Safe after 1.8.5; requires schema through 1.8.4.\n'
        'Then install the ARM64 APK for most phones, or ARMv7 for older 32-bit phones, over the existing app.\n'
        'Package, signing certificate and production backend match 1.8.5. No new permissions.\n\n'
        'Pond Consumption now shows monthly feed, applications, PL, transport and other expenses. Batch navigation is removed.\n'
        'Date corrections move expenses between months; preparation and closed-cycle history are included.\n'
        'Nursery transfers do not add inherited costs a second time. Missing prices and restricted financial access are explicit.\n'
        'Undated opening balances cannot be assigned to a month and are excluded.\n\n'
        f"{test_report['passed']} focused Flutter tests passed; analysis clean; ten isolated database checks passed.\n"
        'The exact SQL bundle was also verified locally. Live deployment and device installation were not tested.\n')
    print(json.dumps({'version': VERSION, 'tests': test_report['passed'], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
