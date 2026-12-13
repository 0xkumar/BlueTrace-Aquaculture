"""Verify the place-autocomplete APK update against the signed boundary release."""
from datetime import datetime, timezone
import hashlib
import json
import shutil
import subprocess
from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION = '1.7.94'
BUILD = 303
STEM = f'BlueTrace-{VERSION}'


def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'Application inputs changed during build'
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert database == json.loads((RELEASE / 'BlueTrace-1.7.93-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.93-build-verification.json').read_text())
    changed = sorted(k for k in set(snapshot) | set(previous['source_sha256']) if snapshot.get(k) != previous['source_sha256'].get(k))
    assert changed == [
        'apps/mobile_flutter/lib/core/data/pond_map_services.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_boundary_screen.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    prior_tests = json.loads((RELEASE / 'BlueTrace-1.7.93-test-source-snapshot.json').read_text())
    assert sorted(k for k in set(tests) | set(prior_tests) if tests.get(k) != prior_tests.get(k)) == [
        'apps/mobile_flutter/test/pond_map_search_test.dart',
        'apps/mobile_flutter/test/pond_place_suggestions_test.dart',
    ]
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    assert checks['passed'] == 96
    probe = json.loads((RELEASE / f'{STEM}-place-service-probe.json').read_text())
    assert probe['suggestion_count'] > 0 and probe['selected_place_resolved'] is True
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    markers = ('map-place-suggestions', 'maxSuggestions', 'magicKey',
               'No matching places. Keep typing or try a nearby town.',
               'Draw Pond', 'Confirm Pond Boundary', 'create_pond_with_boundary_location',
               'edit_pond_details_with_boundary_location', 'pond-picker-sheet', 'pond-preparation-records')
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-place-suggestions-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        item, compiled = inspect(target, abi)
        prior = next(a for a in previous['apks'] if a['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert item['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert item['version_name'] == VERSION
        assert item['version_code'] == BUILD + offset > old['version_code']
        assert item['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert item['signature_v2_verified'] and item['not_debuggable'] and item['zip_integrity_verified']
        assert item['app_label'] == 'BlueTrace' and compiled != old_compiled
        assert all(config[k].encode() in compiled and config[k].encode() in old_compiled for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')) for marker in markers)
        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        assert 'android.permission.ACCESS_FINE_LOCATION' in permissions
        assert 'android.permission.ACCESS_COARSE_LOCATION' in permissions
        assert 'android.permission.ACCESS_BACKGROUND_LOCATION' not in permissions
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True, implementation_markers_present=True)
        apks.append(item)
    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Automatic village/place suggestions after 3 characters and a 350 ms pause.',
                    'Suggestions prefer the current map area; selecting one resolves that exact place.',
                    'Keyboard stays open while typing; selection moves the camera without adding corners.',
                    'Stale suggestions/errors/resolutions cannot replace newer text or move the map.',
                    'Clear, retry, manual search, coordinates, disposal and small-screen keyboard paths verified.'],
        'source_sha256': snapshot, 'changed_application_inputs': changed, 'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.93-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': checks, 'affected_test_failures': 0,
        'full_suite_repeated': False, 'validation_scope': 'All changed service and UI paths plus existing map, pin, form, measurement, pond edit and cycle-navigation regressions.',
        'live_service_probe': probe, 'database_migrations_unchanged': True, 'new_database_migration_required': False,
        'existing_boundary_database_prerequisite': 'BlueTrace-1.7.93-database-update.sql',
        'production_database_modified': False, 'installed_on_device': False,
        'android_gps_verified_on_hardware': False, 'ios_build_verified': False, 'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - automatic place suggestions\n\n'
        'Install arm64-v8a on 64-bit Android; armeabi-v7a is the 32-bit alternative.\n'
        'Signing certificate and package match the previous release, with higher update version codes.\n\n'
        'Open Pond Location -> type at least 3 characters of a village or place.\n'
        'Related suggestions appear after a short pause. Tap one to move to that place.\n'
        'Continue drawing and confirming the pond boundary as before.\n'
        'Fast typing, clearing, failed requests and stale responses are handled without losing the current boundary.\n\n'
        'No NEW database update is needed for this change.\n'
        'If the prior boundary setup was not applied, apply BlueTrace-1.7.93-database-update.sql first.\n'
        'The production database was not modified here.\n\n'
        f'{checks["passed"]} affected Flutter checks passed; static analysis found no issues.\n'
        'Live read-only probe: partial text Bhim returned suggestions and the selected Bhimavaram place resolved.\n'
        'The full app test suite was not repeated for this patch; the affected tests cover the changed paths.\n'
        'APK signatures, update versions, archive integrity and production configuration verified.\n'
        'Installation and real keyboard/GPS/map interaction have not been verified on Android hardware here.\n')
    print(json.dumps({'version': VERSION, 'affected_checks': checks, 'live_place_probe_passed': True,
                      'new_database_migration_required': False, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
