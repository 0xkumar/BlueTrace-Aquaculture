"""Verify the nursery integrity release and its required database update."""

from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.14', 323
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == source, 'Application inputs changed during build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.13-build-verification.json').read_text())
    changed = sorted(k for k in set(source) | set(previous['source_sha256'])
                     if source.get(k) != previous['source_sha256'].get(k))
    assert changed == sorted('apps/mobile_flutter/' + path for path in [
        'lib/core/data/demo_nursery_commit.dart', 'lib/core/data/demo_store_transfers.dart',
        'lib/core/data/nursery_shifting_repository.dart', 'lib/core/data/pond_overview_repository.dart',
        'lib/core/data/quick_input_repository.dart',
        'lib/features/farmer/nursery_shifting_screen.dart', 'pubspec.yaml', 'pubspec.lock',
    ]), changed
    old_database = json.loads((RELEASE / 'BlueTrace-1.8.7-database-source-snapshot.json').read_text())
    migration = ROOT / 'supabase/migrations/202612130001_nursery_transfer_integrity.sql'
    assert [k for k in sorted(set(database) | set(old_database))
            if database.get(k) != old_database.get(k)] == [str(migration.relative_to(ROOT))]
    update = RELEASE / f'{STEM}-database-update.sql'
    assert update.read_bytes() == migration.read_bytes()
    checks = passing_tests(RELEASE / f'{STEM}-tests.log')
    assert checks['passed'] == 163
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    db_checks = (RELEASE / f'{STEM}-database-tests.log').read_text()
    usage_checks = (RELEASE / f'{STEM}-ongoing-usage-tests.log').read_text()
    assert 'FAIL' not in db_checks + usage_checks
    for marker in ['Upgrade repairs legacy feed and costs', 'nursery_transfer_integrity_smoke',
                   'Concurrent expense correction and downstream transfer']:
        assert marker in db_checks, marker
    assert 'Current schema retains ongoing usage and nursery integrity' in usage_checks
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    assert config['APP_ENV'] == 'production' and all(config.values())

    def permissions(apk):
        return sorted(line for line in subprocess.check_output(
            [str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines()
            if line.startswith('uses-permission'))

    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-nursery-integrity-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        prior = next(apk for apk in previous['apks'] if apk['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert meta['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old['version_code']
        assert meta['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable'] and meta['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(config[key].encode() in compiled and config[key].encode() in old_compiled
                   for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
        for marker in ['Transfer Quantity is Too small', 'Retry transfer',
                       'Could not confirm the transfer. Retry to check its result.']:
            assert any(marker.encode(encoding) in compiled
                       for encoding in ['utf-8', 'utf-16le']), marker
        assert permissions(target) == permissions(RELEASE / prior['file'])
        meta.update(certificate_matches_previous=True, update_version_increased=True,
                    production_configuration_matches_previous=True, permissions_unchanged=True)
        apks.append(meta)
    assert inputs() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': source, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True, 'focused_tests': checks,
        'flutter_analysis': 'No issues found',
        'database_checks': db_checks.strip().splitlines(),
        'ongoing_usage_checks': usage_checks.strip().splitlines(),
        'additional_database_migration_required': True,
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'database_prerequisite': 'Existing database updates through BlueTrace 1.8.7',
        'production_database_modified': False,
        'legacy_duplicate_ponds_merged': False,
        'runtime_dependencies_changed': False,
        'dev_dependency_change': 'shared_preferences_platform_interface promoted to direct dev dependency for failure-injection tests',
        'permissions_unchanged': True, 'physical_device_installation_tested': False,
        'emulator_installation_tested': False,
        'known_test_runner_limitation': 'General test-pond-database.sh defers prerequisites needed by 202611080003; focused runners use chronological migrations.',
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks)
        + f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Nursery Transfer integrity\n\n'
        f'FIRST apply {update.name} in the existing Supabase project SQL Editor.\n'
        'Requires the existing database updates through BlueTrace 1.8.7.\n'
        'Installing the APK does not apply SQL. Production has not been updated here.\n\n'
        'Transfers reuse the chosen physical pond and preserve its map and crop history.\n'
        'Source expense changes atomically recalculate affected destinations and subsequent transfers.\n'
        'Transfers whose percentage rounds to zero at six decimal places show: Transfer Quantity is Too small\n'
        'Fixes opening feed, next-day DOC, backdated balance snapshots, safe retries and demo recovery/history.\n'
        'The SQL upgrade repairs saved cost/feed shares; legacy duplicate pond rows are preserved for review.\n\n'
        'Install ARM64 for most current Android phones; ARMv7 is the older 32-bit alternative.\n'
        'Install over the existing app without uninstalling. Package, signing identity and live backend match 1.8.13.\n'
        '163 focused Flutter tests passed; static analysis clean. Database upgrade/reapply, chained expenses, rollback, concurrency and ongoing usage checks passed.\n'
        'Physical device and emulator installation were not tested.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': checks['passed'],
                      'database_update': update.name, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
