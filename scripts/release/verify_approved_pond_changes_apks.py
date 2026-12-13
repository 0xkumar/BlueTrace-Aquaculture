"""Verify the APK update containing the approved Store and pond changes."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.89'
BUILD = 298
STEM = f'BlueTrace-{VERSION}'
VARIANT = 'pond-store-refinements'
PREVIOUS = RELEASE / 'BlueTrace-1.7.88-build-verification.json'
SNAPSHOT = RELEASE / f'{STEM}-source-snapshot.json'
TEST_SNAPSHOT = RELEASE / f'{STEM}-test-source-snapshot.json'
DATABASE_SNAPSHOT = RELEASE / f'{STEM}-database-source-snapshot.json'
DEFINES = RELEASE / '.warehouse-design-check/production-defines.json'


def hashes(paths):
    return {
        str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
        for p in sorted(paths) if p.is_file()
    }


def save(path, data):
    path.write_text(json.dumps(data, indent=2) + '\n')


def passing_tests(path):
    text = path.read_text()
    result = re.search(r'\+(\d+)(?:\s+~(\d+))?: All tests passed!', text)
    assert result and '[E]' not in text, f'Affected checks failed: {path.name}'
    return {'log': path.name, 'passed': int(result[1]), 'skipped': int(result[2] or 0)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        save(SNAPSHOT, source_hashes())
        save(TEST_SNAPSHOT, hashes((MOBILE / 'test').rglob('*')))
        save(DATABASE_SNAPSHOT, hashes((ROOT / 'supabase/migrations').glob('*.sql')))
        print('Recorded application, test and database source hashes before building.')
        return

    snapshot = json.loads(SNAPSHOT.read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    assert json.loads(TEST_SNAPSHOT.read_text()) == hashes((MOBILE / 'test').rglob('*'))
    assert json.loads(DATABASE_SNAPSHOT.read_text()) == hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    previous = json.loads(PREVIOUS.read_text())
    changed = sorted(p for p in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(p) != previous['source_sha256'].get(p))
    assert changed == sorted([
        'apps/mobile_flutter/lib/core/domain/pond_history_phase.dart',
        'apps/mobile_flutter/lib/features/farmer/inline_pond_record_form.dart',
        'apps/mobile_flutter/lib/features/farmer/inventory_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_history_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_overview_content.dart',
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
    markers = ('pond-preparation-records', 'Records saved', 'Recorded cost',
               'pond-history-section-', 'Pond Preparation', 'During cycle')
    removed = ('You can Add Pond Preparation Data now',
               'Cycle data will appear after stocking.', 'pond-history-phase-')
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'{STEM}-{VARIANT}-live-{abi}.apk'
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
        assert all(all(marker.encode(encoding) not in compiled for encoding in ('utf-8', 'utf-16le')) for marker in removed), 'Superseded preparation or history UI remains in APK'
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    requested_ui_markers_present=True, superseded_ui_markers_absent=True)
        apks.append(item)

    assert source_hashes() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Consumption product selectors respect Store visibility after category changes; saved records remain readable.',
            'Approved preparation overview with records and cost, matching the existing overview style.',
            'Native history tables grouped by preparation and cultivation, without phase controls.',
            'Stocking-day records remain during cycle.',
            'Lighter quantity placeholder in Add a Store Record.',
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
        'visual_evidence': [
            'preview/pond-preparation-approved-implemented',
            'preview/pond-preparation-refined-preview/implemented-history.png',
            'preview/pond-preparation-refined-preview/implemented-store-placeholder.png',
        ],
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - approved pond and Store changes\n\n'
        'Use the arm64-v8a APK on 64-bit Android phones. The armeabi-v7a APK is for 32-bit Android.\n'
        'Install the matching APK over the existing BlueTrace app. Package identity and signing certificate\n'
        'match 1.7.88, and each APK has a higher Android version code.\n\n'
        'Included changes:\n'
        '- Consumption pickers respect Store visibility after product category edits.\n'
        '- The approved preparation overview shows records and recorded cost using the running overview style.\n'
        '- Pond History uses the existing tables under Pond Preparation and During cycle headings.\n'
        '- Stocking-day entries belong to During cycle.\n'
        '- The quantity example 10 in Add a Store Record is lighter.\n'
        '- Blocks behavior is unchanged, as requested.\n\n'
        f'Validation: {affected["passed"]} affected tests passed; Flutter analysis has no issues.\n'
        f'Complete suite: {passed} passed, {skipped} skipped, {failed} previously recorded fixture failures; no new failures.\n'
        'APK signatures, upgrade versions, live configuration and archive integrity were verified.\n'
        'No new database migration is needed beyond the existing 1.7.85 preparation prerequisite.\n'
        'The production database was not modified. These APKs were not installed on a physical device here.\n'
    )
    print(json.dumps({
        'version': VERSION, 'affected_checks_passed': affected['passed'],
        'full_suite_passed': passed, 'known_baseline_failures': failed,
        'new_full_suite_failures': [], 'apks': apks,
    }, indent=2))


if __name__ == '__main__':
    main()
