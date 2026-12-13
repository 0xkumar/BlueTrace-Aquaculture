"""Verify the approved pond picker update against the previous signed APKs."""

import argparse
from datetime import datetime, timezone
import json
import re
import shutil

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.90'
BUILD = 299
STEM = f'BlueTrace-{VERSION}'
PREVIOUS = RELEASE / 'BlueTrace-1.7.89-build-verification.json'
SNAPSHOT = RELEASE / f'{STEM}-source-snapshot.json'
TEST_SNAPSHOT = RELEASE / f'{STEM}-test-source-snapshot.json'
DATABASE_SNAPSHOT = RELEASE / f'{STEM}-database-source-snapshot.json'
DEFINES = RELEASE / '.warehouse-design-check/production-defines.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        save(SNAPSHOT, source_hashes())
        save(TEST_SNAPSHOT, hashes((MOBILE / 'test').rglob('*')))
        save(DATABASE_SNAPSHOT, hashes((ROOT / 'supabase/migrations').glob('*.sql')))
        print('Recorded application, test and database inputs before building.')
        return

    snapshot = json.loads(SNAPSHOT.read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    assert json.loads(TEST_SNAPSHOT.read_text()) == hashes((MOBILE / 'test').rglob('*'))
    assert json.loads(DATABASE_SNAPSHOT.read_text()) == hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    previous = json.loads(PREVIOUS.read_text())
    changed = sorted(p for p in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(p) != previous['source_sha256'].get(p))
    assert changed == sorted([
        'apps/mobile_flutter/lib/core/data/local_crops_repository.dart',
        'apps/mobile_flutter/lib/core/data/pond_selection_repository.dart',
        'apps/mobile_flutter/lib/core/domain/crop_name.dart',
        'apps/mobile_flutter/lib/core/widgets/aqua_dropdown.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_cycles_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_selection_sheet.dart',
        'apps/mobile_flutter/lib/features/farmer/quick_cycle_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/quick_input_screen.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ]), f'Unexpected application changes: {changed}'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    affected = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', full)))
    known = set(previous['preexisting_failures_reproduced_on_before_change_code'])
    assert set(failures) <= known, f'New full-suite failures: {set(failures) - known}'
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', full)
    assert counts, 'Full suite did not finish'
    passed, skipped, failed = int(counts[1]), int(counts[2] or 0), int(counts[3] or 0)
    assert failed == len(failures)

    configuration = json.loads(DEFINES.read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    public_values = [configuration[k].encode() for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    markers = ('pond-picker-sheet', 'quick-input-pond-selector', 'choose-pond-',
               'Select Pond First', ' - Cycle', ' - Not started',
               'pond-preparation-records', 'pond-history-section-',
               'Pond Preparation', 'During cycle')
    removed = ('Summer Crop', 'Winter Crop', 'Rainy Crop',
               'You can Add Pond Preparation Data now',
               'Cycle data will appear after stocking.', 'pond-history-phase-')
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'{STEM}-pond-picker-live-{abi}.apk'
        shutil.copy2(built, target)
        item, compiled = inspect(target, abi)
        baseline = next(a for a in previous['apks'] if a['abi'] == abi)
        old, old_compiled = inspect(RELEASE / baseline['file'], abi)
        assert item['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert item['version_name'] == VERSION
        assert item['version_code'] == BUILD + offset > old['version_code']
        assert item['certificate_sha256'] == old['certificate_sha256'] == baseline['certificate_sha256']
        assert item['signature_v2_verified'] and item['not_debuggable'] and item['zip_integrity_verified']
        assert item['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(value in compiled and value in old_compiled for value in public_values)
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')) for marker in markers), 'Requested UI missing from APK'
        assert all(all(marker.encode(encoding) not in compiled for encoding in ('utf-8', 'utf-16le')) for marker in removed), 'Retired UI remains in APK'
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    requested_ui_markers_present=True, retired_ui_markers_absent=True)
        apks.append(item)

    assert source_hashes() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Quick Input requires explicit pond selection in the approved bottom sheet.',
            'Running rows show pond, numbered cycle and physical stocking date in dd/MM/yyyy.',
            'Unstocked rows show Pond name - Not started.',
            'Start Cycle lists ready ponds; Close Cycle lists running ponds.',
            'Old generic drafts cannot silently restore a different pond or record type.',
            'Seasonal crop presets and cycle grouping labels removed; saved cycle records retained.',
            'All approved pond preparation, history and Store changes from 1.7.89 retained.',
        ],
        'blocks_filter_scope': 'Unchanged, as requested.',
        'source_sha256': snapshot, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed,
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': affected,
        'full_suite_passed': passed, 'full_suite_skipped': skipped,
        'full_suite_all_passed': failed == 0,
        'preexisting_failure_count': failed,
        'preexisting_failures_reproduced_on_before_change_code': failures,
        'preexisting_failure_baseline': PREVIOUS.name,
        'new_full_suite_failures': [],
        'new_database_migration_required': False,
        'existing_database_prerequisite': previous['existing_database_prerequisite'],
        'production_database_modified': False, 'installed_on_device': False,
        'visual_evidence': {
            'path': 'preview/quick-input-pond-picker-implemented-20261206',
            'source': 'Flutter WidgetTester / RepaintBoundary; not device screenshots',
            'viewports': ['phone', 'narrow phone with 1.5 text scale', 'tablet'],
            'approved_sheet_pixel_comparison': 'Exact match at all three viewports',
            'android_emulator_or_device_available': False,
            'native_finish_review': 'Limited: Android device captures unavailable',
        },
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - approved pond picker\n\n'
        'Install arm64-v8a on a 64-bit Android phone; armeabi-v7a is the 32-bit alternative.\n'
        'Both APKs match the previous package and signing certificate, with higher version codes.\n\n'
        'Quick Input now asks for a pond instead of opening a random pond.\n'
        'The approved bottom sheet shows Pond 1 - Cycle1 - 20/01/2026 using the stocking date,\n'
        'or Pond name - Not started for unstocked ponds. Seasonal grouping labels are removed.\n'
        'Earlier approved preparation, history, category and quantity-placeholder fixes are included.\n'
        'Blocks behavior is unchanged as requested.\n\n'
        f'Validation: {affected["passed"]} affected tests passed; Flutter analysis found no issues.\n'
        f'Complete suite: {passed} passed, {skipped} skipped, {failed} known baseline failures; no new failures.\n'
        'APK signatures, update version codes, production configuration and archive integrity verified.\n'
        'Phone, large-text and tablet widget captures match the approved sheet layout.\n'
        'No emulator or connected Android device was available; installation and native captures were not tested.\n'
        'No new database migration is required beyond the existing preparation prerequisite.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': affected['passed'],
                      'full_suite_passed': passed, 'known_baseline_failures': failed,
                      'new_full_suite_failures': [], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
