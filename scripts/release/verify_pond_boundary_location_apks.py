"""Verify the approved required-boundary APK update and its rollout bundle."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import subprocess
from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION = '1.7.93'
BUILD = 302
STEM = f'BlueTrace-{VERSION}'


def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'Application inputs changed during build'
    assert json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text()) == hashes((MOBILE / 'test').rglob('*'))
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text()) == database
    previous = json.loads((RELEASE / 'BlueTrace-1.7.92-build-verification.json').read_text())
    old_database = json.loads((RELEASE / 'BlueTrace-1.7.92-database-source-snapshot.json').read_text())
    migration = 'supabase/migrations/202612060002_pond_boundary_location.sql'
    assert [k for k in sorted(set(database) | set(old_database)) if database.get(k) != old_database.get(k)] == [migration]
    update = RELEASE / f'{STEM}-database-update.sql'
    assert update.read_text() == (ROOT / 'supabase/migrations/202612060001_pond_location_pin.sql').read_text() + '\n' + (ROOT / migration).read_text()
    changed = sorted(k for k in set(snapshot) | set(previous['source_sha256']) if snapshot.get(k) != previous['source_sha256'].get(k))
    assert changed == sorted([
        'apps/mobile_flutter/lib/core/data/pond_edit_repository.dart',
        'apps/mobile_flutter/lib/core/data/quick_input_repository.dart',
        'apps/mobile_flutter/lib/core/domain/pond_boundary.dart',
        'apps/mobile_flutter/lib/features/farmer/add_pond_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_boundary_field.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_boundary_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_edit_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_form_controls.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ]), changed
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    assert checks['passed'] == 69
    creation_rerun = passing_tests(RELEASE / f'{STEM}-creation-rerun.log')
    assert creation_rerun['passed'] == 2
    full_run_test_snapshot = json.loads((RELEASE / f'{STEM}-full-run-test-source-snapshot.json').read_text())
    final_tests = hashes((MOBILE / 'test').rglob('*'))
    assert [k for k in sorted(set(full_run_test_snapshot) | set(final_tests)) if full_run_test_snapshot.get(k) != final_tests.get(k)] == ['apps/mobile_flutter/test/pond_cycle_creation_test.dart']
    db_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in db_log and 'migration reapplied safely' in db_log
    db_checks = [line[5:] for line in db_log.splitlines() if line.startswith('PASS ')][:-1]
    assert len(db_checks) == 7
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    initial_failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', full)))
    resolved = {f'pond_cycle_creation_test.dart: pond saves without a cycle; popup navigation {value}' for value in ('true', 'false')}
    assert resolved <= set(initial_failures)
    failures = sorted(set(initial_failures) - resolved)
    assert set(failures) <= set(previous['preexisting_failures_reproduced_on_before_change_code']), failures
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', full)
    assert counts, 'Full regression run did not finish'
    initial_passed, skipped, initial_failed = int(counts[1]), int(counts[2] or 0), int(counts[3] or 0)
    assert initial_failed == len(initial_failures)
    passed, failed = initial_passed + len(resolved), initial_failed - len(resolved)
    assert failed == len(failures)
    assert passed >= previous['full_suite_passed']
    assert 'All tests passed!' in (RELEASE / f'{STEM}-ui-render.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    markers = ('Draw Pond', 'Confirm Pond Boundary', 'Pond boundary saved', 'map_boundary_geojson',
               'create_pond_with_boundary_location', 'edit_pond_details_with_boundary_location',
               'pond-picker-sheet', 'pond-preparation-records', 'pond-history-section-')
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-boundary-live-{abi}.apk'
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
        assert all(config[k].encode() in compiled and config[k].encode() in old_compiled for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')) for marker in markers)
        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        assert 'android.permission.ACCESS_FINE_LOCATION' in permissions
        assert 'android.permission.ACCESS_COARSE_LOCATION' in permissions
        assert 'android.permission.ACCESS_BACKGROUND_LOCATION' not in permissions
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    implementation_markers_present=True)
        apks.append(item)
    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Required boundary in Create Pond; compact Draw Pond field.',
                    'Satellite map corner drawing, dragging, undo, clear, search and foreground GPS.',
                    'Edit Pond supports saved outlines, historical geometry and old pin starting positions.',
                    'Visible Acres/Feet selectors and clearer pond setup outlines.',
                    'Boundary location is saved atomically and independently of entered size/depth.',
                    'Historical footprints survive size corrections; ordinary edits preserve unchanged outlines.'],
        'source_sha256': snapshot, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.92-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': checks,
        'creation_navigation_rerun': creation_rerun,
        'initial_full_suite_passed': initial_passed, 'initial_full_suite_failed': initial_failed,
        'resolved_after_creation_fixture_update': sorted(resolved),
        'full_suite_repeated_after_test_only_correction': False,
        'database_checks': db_checks, 'migration_reapplication_verified': True,
        'full_suite_passed': passed, 'full_suite_skipped': skipped,
        'preexisting_failure_count': failed,
        'preexisting_failures_reproduced_on_before_change_code': failures,
        'new_full_suite_failures': [], 'new_database_migration_required': True,
        'database_update': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'production_database_modified': False, 'installed_on_device': False,
        'android_gps_verified_on_hardware': False, 'ios_build_verified': False,
        'visual_evidence': 'preview/pond-boundary-implemented-20261206 (Flutter widget renders, not hardware captures)',
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in apks)
        + f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - required pond boundary\n\n'
        f'FIRST: apply {update.name} in the existing Supabase project SQL Editor.\n'
        'This bundle includes the prior pin update and the boundary update and is safe to reapply.\n'
        'The production database has not been modified here.\n'
        'Then install arm64-v8a on 64-bit Android; armeabi-v7a is the 32-bit alternative.\n'
        'The package and signing certificate match 1.7.92, with higher update version codes.\n\n'
        'Create Pond requires Draw Pond -> tap at least 3 corners -> Confirm Pond Boundary.\n'
        'Search or GPS only moves the camera. Drag corners to adjust; Undo and Clear are available.\n'
        'Edit Pond can reopen and change boundaries; existing unmapped ponds remain editable.\n'
        'Acres and Feet are visible at the right of their fields, with clearer outlines.\n'
        'Entered size/depth remain the source for calculations. Prior app features are retained.\n\n'
        f'{checks["passed"]} affected Flutter checks and {len(db_checks)} database groups passed. Static analysis is clean.\n'
        f'Full run plus targeted rerun: {passed} passed, {skipped} skipped, {failed} existing baseline failures; no new failures.\n'
        'Two older creation fixtures were updated to confirm the new required boundary, then rerun successfully.\n'
        'Signatures, update version codes, production configuration and APK integrity verified.\n'
        'Installation, GPS and real map gestures have not been tested on Android hardware here.\n')
    print(json.dumps({'version': VERSION, 'checks': checks, 'database_groups': len(db_checks),
                      'full_suite_passed': passed, 'known_baseline_failures': failed, 'new_failures': [], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
