"""Verify the location-pin release, migration, and update compatibility."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import subprocess

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, source_hashes, inspect

VERSION = '1.7.92'
BUILD = 301
STEM = f'BlueTrace-{VERSION}'


def inputs():
    result = source_hashes()
    ios = MOBILE / 'ios/Runner/Info.plist'
    result[str(ios.relative_to(ROOT))] = hashlib.sha256(ios.read_bytes()).hexdigest()
    return result


def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'Application inputs changed during build'
    assert json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text()) == hashes((MOBILE / 'test').rglob('*'))
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text()) == database
    previous = json.loads((RELEASE / 'BlueTrace-1.7.91-build-verification.json').read_text())
    baseline = json.loads((RELEASE / 'BlueTrace-1.7.90-build-verification.json').read_text())
    old_database = json.loads((RELEASE / 'BlueTrace-1.7.90-database-source-snapshot.json').read_text())
    migration = 'supabase/migrations/202612060001_pond_location_pin.sql'
    assert [k for k in sorted(set(database) | set(old_database))
            if database.get(k) != old_database.get(k)] == [migration]
    update = RELEASE / f'{STEM}-database-update.sql'
    assert update.read_bytes() == (ROOT / migration).read_bytes()
    changed = sorted(k for k in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(k) != previous['source_sha256'].get(k))
    assert changed == sorted([
        'apps/mobile_flutter/android/app/src/main/AndroidManifest.xml',
        'apps/mobile_flutter/android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
        'apps/mobile_flutter/ios/Runner/Info.plist',
        'apps/mobile_flutter/lib/core/data/pond_edit_repository.dart',
        'apps/mobile_flutter/lib/core/data/pond_map_services.dart',
        'apps/mobile_flutter/lib/core/data/quick_input_repository.dart',
        'apps/mobile_flutter/lib/core/domain/pond_location.dart',
        'apps/mobile_flutter/lib/features/farmer/add_pond_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_edit_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_location_field.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_location_screen.dart',
        'apps/mobile_flutter/pubspec.yaml', 'apps/mobile_flutter/pubspec.lock',
    ]), changed
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    db_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in db_log and 'migration reapplied safely' in db_log
    db_checks = [line[5:] for line in db_log.splitlines() if line.startswith('PASS ')][:-1]
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', full)))
    assert set(failures) <= set(baseline['preexisting_failures_reproduced_on_before_change_code']), failures
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', full)
    assert counts, 'Full regression run did not finish'
    passed, skipped, failed = int(counts[1]), int(counts[2] or 0), int(counts[3] or 0)
    assert failed == len(failures)
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    markers = ('Locate Pond', 'Confirm Location', 'Change Pond Location',
               'pin_latitude', 'create_pond_with_location', 'edit_pond_details_with_location',
               'pond-picker-sheet', 'pond-preparation-records', 'pond-history-section-')
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-location-pin-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        item, compiled = inspect(target, abi)
        old_meta = next(a for a in previous['apks'] if a['abi'] == abi)
        old, old_compiled = inspect(RELEASE / old_meta['file'], abi)
        assert item['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert item['version_name'] == VERSION
        assert item['version_code'] == BUILD + offset > old['version_code']
        assert item['certificate_sha256'] == old['certificate_sha256'] == old_meta['certificate_sha256']
        assert item['signature_v2_verified'] and item['not_debuggable'] and item['zip_integrity_verified']
        assert item['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(config[k].encode() in compiled and config[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')) for marker in markers)
        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        assert 'android.permission.ACCESS_FINE_LOCATION' in permissions
        assert 'android.permission.ACCESS_COARSE_LOCATION' in permissions
        assert 'android.permission.ACCESS_BACKGROUND_LOCATION' not in permissions
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    foreground_location_permissions_verified=True,
                    background_location_permission_absent=True)
        apks.append(item)
    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Optional location pin in Create Pond and Edit Pond.',
                    'GPS/search move the map; explicit confirmation selects the pond.',
                    'Pin storage is separate from area, depth and legacy boundary geometry.',
                    'Normal edits preserve pins, including changes saved on another device.',
                    'Creation and editing commit pin and form details atomically.'],
        'source_sha256': snapshot, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.91-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': checks,
        'database_checks': db_checks, 'migration_reapplication_verified': True,
        'full_suite_passed': passed, 'full_suite_skipped': skipped,
        'preexisting_failure_count': failed,
        'preexisting_failures_reproduced_on_before_change_code': failures,
        'new_full_suite_failures': [],
        'new_database_migration_required': True,
        'database_update': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'production_database_modified': False, 'installed_on_device': False,
        'android_gps_verified_on_hardware': False,
        'ios_build_verified': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in apks)
        + f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - pond location pin\n\n'
        f'FIRST: apply {update.name} in the existing Supabase project SQL Editor.\n'
        'This tested update can be reapplied safely. The production database was not modified here.\n'
        'Then install arm64-v8a on 64-bit Android; armeabi-v7a is the 32-bit alternative.\n'
        'The package and signing certificate match 1.7.91, with higher update version codes.\n\n'
        'Create Pond and Edit Pond now offer Locate Pond. Search or use current location,\n'
        'tap the actual pond, confirm its pin, then save the form. Location is optional.\n'
        'Entered size/depth, area calculations, cycle data and prior changes are retained.\n'
        'The pin is preserved during ordinary pond edits. GPS permission denial allows manual mapping.\n\n'
        f'{checks["passed"]} affected Flutter checks passed; static analysis found no issues.\n'
        f'{len(db_checks)} database regression groups passed; migration reapplication verified.\n'
        f'Complete suite: {passed} passed, {skipped} skipped, {failed} known baseline failures; no new failures.\n'
        'Signatures, upgrade codes, live configuration, archive integrity and foreground permissions verified.\n'
        'Installation, physical GPS and real map gestures were not tested on Android hardware here.\n'
    )
    print(json.dumps({'version': VERSION, 'checks': checks, 'database_checks': db_checks,
                      'full_suite_passed': passed, 'known_baseline_failures': failed,
                      'new_failures': [], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
