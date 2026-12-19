"""Verify the calculation release, migration bundle and signed update identity."""
from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.15', 324
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == source, 'Application inputs changed during build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.14-build-verification.json').read_text())
    changed = sorted(k for k in set(source) | set(previous['source_sha256'])
                     if source.get(k) != previous['source_sha256'].get(k))
    assert changed == sorted('apps/mobile_flutter/' + path for path in [
        'lib/core/data/app_repository.dart', 'lib/core/data/demo_store_transfers.dart',
        'lib/core/data/inventory_repository.dart', 'lib/core/data/nursery_shifting_repository.dart',
        'lib/core/data/pond_overview_repository.dart', 'lib/core/data/pond_record_repository.dart',
        'lib/core/data/quick_input_repository.dart', 'lib/core/data/sampling_repository.dart',
        'lib/core/data/store_edit_repository.dart', 'lib/core/domain/crop_feed_accounting.dart',
        'lib/core/domain/shared_pond_insights.dart', 'lib/features/farmer/farmer_screens.dart',
        'pubspec.yaml',
    ]), changed
    old_database = json.loads((RELEASE / 'BlueTrace-1.8.14-database-source-snapshot.json').read_text())
    migration = ROOT / 'supabase/migrations/202612130002_nursery_calculation_consistency.sql'
    assert [k for k in sorted(set(database) | set(old_database))
            if database.get(k) != old_database.get(k)] == [str(migration.relative_to(ROOT))]
    prior_migration = ROOT / 'supabase/migrations/202612130001_nursery_transfer_integrity.sql'
    assert prior_migration.read_bytes() == (RELEASE / 'BlueTrace-1.8.14-database-update.sql').read_bytes()
    update = RELEASE / f'{STEM}-database-update.sql'
    expected = (b'-- BlueTrace 1.8.15. Apply both migrations in order. Each is safe to reapply.\n\n'
                + prior_migration.read_bytes() + b'\n\n' + migration.read_bytes())
    assert update.read_bytes() == expected
    checks = passing_tests(RELEASE / f'{STEM}-tests.log')
    assert checks['passed'] == 597 and checks['skipped'] == 2
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    db_checks = (RELEASE / f'{STEM}-database-tests.log').read_text()
    usage_checks = (RELEASE / f'{STEM}-ongoing-usage-tests.log').read_text()
    assert 'FAIL' not in db_checks + usage_checks
    for marker in ['Calculation upgrade preserves closed crop records',
                   'Nursery repair and calculation migrations reapply safely',
                   'nursery_calculation_consistency_smoke', 'farm_reset_smoke',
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
        target = RELEASE / f'{STEM}-nursery-calculations-live-{abi}.apk'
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
        for marker in ['get_pond_crop_feed_breakdown',
                       'FCR = (opening feed + recorded cycle feed + inherited feed − transferred feed) ÷ estimated biomass.',
                       'Transfer Quantity is Too small']:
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
        'database_prerequisite': 'Existing updates through 202612120001_nursery_ongoing_store_usage.sql',
        'production_database_modified': False, 'legacy_duplicate_ponds_merged': False,
        'runtime_dependencies_changed': False, 'permissions_unchanged': True,
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks)
        + f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Nursery calculations\n\n'
        f'FIRST apply {update.name} in the existing Supabase project SQL Editor.\n'
        'Requires existing database migrations through 202612120001. The bundle includes\n'
        'the 1.8.14 integrity repair followed by the new calculation update; both can be reapplied.\n'
        'Installing the APK does not apply SQL. Production has not been updated here.\n\n'
        'Opening 50 kg with a 20% transfer now leaves 40 kg at source and 10 kg at destination.\n'
        'Feed totals and dated FCR include opening, daily feed and signed nursery allocations.\n'
        'Feed, daily details, samples and Store usage are separated by crop, including same-day reuse.\n'
        'After an outgoing transfer, feed-based estimates wait for feed on a later day; sampled weight stays visible.\n'
        'Cumulative rounding conserves small feed and monetary pools across destinations.\n'
        'Includes the prior duplicate-pond, tiny-transfer, expense-recalculation and retry fixes.\n\n'
        'Install ARM64 for most current Android phones; ARMv7 is the older 32-bit alternative.\n'
        'Install over the existing app without uninstalling. Package, signing identity and live backend match 1.8.14.\n'
        '597 affected Flutter tests passed, 2 skipped; static analysis clean. Local database\n'
        'upgrade, reapply, conservation, crop isolation, FIFO preservation, rollback, concurrency,\n'
        'ongoing usage and farm reset checks passed. No further regressions found in these checks.\n'
        'Physical device and emulator installation were not tested.\n')
    print(json.dumps({'version': VERSION, 'tests': checks,
                      'database_update': update.name, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
