"""Verify the nursery ongoing-usage repair and update-compatible APKs."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import subprocess

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs
from verify_approved_pond_changes_apks import hashes, save, passing_tests

VERSION, BUILD = '1.8.5', 314
STEM = f'BlueTrace-{VERSION}'
MIGRATION = ROOT / 'supabase/migrations/202612120001_nursery_ongoing_store_usage.sql'


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.4-build-verification.json').read_text())
    old_source = previous['source_sha256']
    changed = sorted(k for k in set(source) | set(old_source) if source.get(k) != old_source.get(k))
    assert changed == sorted('apps/mobile_flutter/' + p for p in [
        'lib/core/data/inventory_repository.dart', 'lib/core/data/pond_record_repository.dart',
        'lib/core/data/store_edit_repository.dart', 'lib/core/data/store_lifecycle_repository.dart', 'pubspec.yaml',
    ]), changed
    assert source['apps/mobile_flutter/pubspec.lock'] == old_source['apps/mobile_flutter/pubspec.lock']
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    old_tests = json.loads((RELEASE / 'BlueTrace-1.8.4-test-source-snapshot.json').read_text())
    assert [k for k in sorted(set(tests) | set(old_tests)) if tests.get(k) != old_tests.get(k)] == [
        'apps/mobile_flutter/test/nursery_post_transfer_usage_test.dart']
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    old_database = json.loads((RELEASE / 'BlueTrace-1.8.4-database-source-snapshot.json').read_text())
    assert [k for k in sorted(set(database) | set(old_database)) if database.get(k) != old_database.get(k)] == [str(MIGRATION.relative_to(ROOT))]
    sql = RELEASE / f'{STEM}-database-update.sql'
    assert sql.read_bytes() == MIGRATION.read_bytes()
    test_report = passing_tests(RELEASE / f'{STEM}-tests.log')
    assert test_report['passed'] == 134
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    db_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in db_log and db_log.count('PASS ') == 8, db_log
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-nursery-usage-fix-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        prior = next(p for p in previous['apks'] if p['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable'] and result['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(configuration[k].encode() in compiled and configuration[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        for marker in ['Moon Phase', 'Made with', 'home-fixed-header', 'Choose a later date for ongoing usage.']:
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')), marker
        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        prior_permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(RELEASE / prior['file'])], text=True)
        assert sorted(p for p in permissions.splitlines() if p.startswith('uses-permission')) == sorted(
            p for p in prior_permissions.splitlines() if p.startswith('uses-permission'))
        result.update(certificate_matches_previous=True, update_version_increased=True,
                      production_configuration_matches_previous=True, permissions_unchanged=True)
        apks.append(result)
    assert inputs() == source
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Allow ongoing feed/application records in active source and receiving ponds after a nursery transfer.',
                    'Protect closed cycles and source records dated on/before an outgoing transfer day.',
                    'Preserve transferred history, purchase protection, FIFO costing and farm reset.'],
        'source_sha256': source, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed, 'focused_tests': test_report, 'analysis': 'No issues found',
        'database_checks': db_log.strip().splitlines(),
        'database_update_file': sql.name, 'database_update_sha256': hashlib.sha256(sql.read_bytes()).hexdigest(),
        'additional_database_migration_required': True, 'production_database_modified': False,
        'dependencies_unchanged': True, 'permissions_unchanged': True,
        'legacy_fixture_note': 'store_entry_edits_smoke.sql has the same pre-existing package-variant assertion before and after the migration; reproduced separately.',
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{a['sha256']}  {a['file']}\n" for a in apks) + f"{report['database_update_sha256']}  {sql.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - nursery ongoing usage fix\n\n'
        f'FIRST apply {sql.name} in the existing Supabase project SQL Editor.\n'
        'Installing the APK does not update the database. The live SQL update has not been applied here.\n'
        'This incremental update requires the existing database migrations shipped through BlueTrace 1.8.4.\n'
        'The update changes validation functions/triggers; it does not reset farms or delete records.\n\n'
        'Install arm64-v8a for most Android phones; armeabi-v7a is the older 32-bit alternative.\n'
        'Install over the existing app without uninstalling. Package, signing certificate and backend match 1.8.4.\n\n'
        'Pond B accepts its own feed/application records from its transfer date.\n'
        'An active Pond A with remaining stock accepts records dated after its latest outgoing transfer day.\n'
        'Source records on or before the transfer day and all closed-cycle history stay protected.\n'
        'Repeated or chained transfers apply the same rule to each source cycle.\n\n'
        '134 focused Flutter tests passed; static analysis clean. Eight isolated database checks passed, including reproducing the old error, repeatable migration, nursery records, inventory balance, history protection and farm reset.\n'
        'An unrelated legacy Store fixture assertion was reproduced on both the old and updated schemas.\n'
        'Device/emulator installation and live database deployment were not tested.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': test_report['passed'], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
