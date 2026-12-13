"""Verify the Compact Lagoon update against the preceding live APKs."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs

VERSION = '1.7.95'
BUILD = 304
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.7.95-before-compact-lagoon'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        save(RELEASE / f'{STEM}-source-snapshot.json', inputs())
        save(RELEASE / f'{STEM}-test-source-snapshot.json', hashes((MOBILE / 'test').rglob('*')))
        save(RELEASE / f'{STEM}-database-source-snapshot.json', hashes((ROOT / 'supabase/migrations').glob('*.sql')))
        print('Recorded application, test and database inputs before building.')
        return

    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'Application changed during build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    assert database == json.loads((RELEASE / 'BlueTrace-1.7.94-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.94-build-verification.json').read_text())
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    changed = sorted(k for k in set(snapshot) | set(before) if snapshot.get(k) != before.get(k))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    assert before == previous['source_sha256'], 'Task baseline differs from preceding release'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    verdict = ROOT / 'preview/compact-lagoon-implemented/review-verdict.md'
    assert 'disposition: ship' in verdict.read_text()
    home_checks = passing_tests(RELEASE / f'{STEM}-home-tests.log')
    affected_text = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', affected_text)))
    baseline = json.loads((RELEASE / 'BlueTrace-1.7.93-build-verification.json').read_text())
    assert set(failures) <= set(baseline['preexisting_failures_reproduced_on_before_change_code']), failures
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', affected_text)
    assert counts, 'Affected suite did not finish'
    passed, skipped, failed = int(counts[1]), int(counts[2] or 0), int(counts[3] or 0)
    assert failed == len(failures)
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    markers = (
        'farm-overview-card', 'home-harvest-banner', 'home-tool-',
        'Estimated biomass', 'Estimated survival', 'Includes retained pond estimates.',
        'Load failed · Retry', 'Best harvest price', 'Explore support',
        'pond-picker-sheet', 'pond-preparation-records', 'map-place-suggestions',
    )
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-compact-lagoon-live-{abi}.apk'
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
        assert all(config[k].encode() in compiled and config[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le', 'latin-1')) for marker in markers)
        with zipfile.ZipFile(target) as archive:
            asset = 'assets/images/harvest-support-hero.webp'
            assert archive.read(f'assets/flutter_assets/{asset}') == (MOBILE / asset).read_bytes()
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    requested_home_implementation_present=True, harvest_photo_matches_source=True)
        apks.append(item)
    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Compact teal overview with four white live-data metric cards.',
                    'Eight existing tools in two rows.',
                    'Compact, fully visible Harvest Support banner on tested phones.',
                    'Retains existing value eligibility, refresh and missing-data handling.'],
        'source_sha256': snapshot, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.94-build-verification.json',
        'flutter_analysis': 'No issues found', 'home_flutter_checks': home_checks,
        'affected_suite_passed': passed, 'affected_suite_skipped': skipped,
        'preexisting_failure_count': failed,
        'preexisting_failures_documented_in_1_7_93': failures,
        'new_affected_suite_failures': [], 'full_suite_repeated': False,
        'visual_evidence': 'preview/compact-lagoon-implemented: actual Flutter widget renders with real fonts and photo; not device captures.',
        'review': 'preview/compact-lagoon-implemented/review.md',
        'review_verdict': 'preview/compact-lagoon-implemented/review-verdict.md',
        'new_database_migration_required': False, 'production_database_modified': False,
        'installed_on_device': False, 'ios_build_verified': False, 'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Compact Lagoon home\n\n'
        'Install the arm64-v8a APK over the existing app on a 64-bit Android phone.\n'
        'Use armeabi-v7a for older 32-bit Android phones. Do not uninstall first.\n'
        'Package, signing certificate and live configuration match 1.7.94; version codes are higher.\n'
        'No new database update is required for this UI release.\n\n'
        'The homepage has a compact teal overview with four white metric cards,\n'
        'eight tools in two rows and a compact Harvest Support banner.\n'
        'Actual farm totals and estimate eligibility remain connected to existing providers.\n\n'
        f'{home_checks["passed"]} homepage checks passed; static analysis found no issues.\n'
        f'Broader affected suite: {passed} passed, {skipped} skipped, {failed} documented baseline failures; no new failures.\n'
        'Visual evidence is rendered Flutter widgets. Installation and device interaction were not tested here.\n'
    )
    print(json.dumps({k: report[k] for k in ('version', 'home_flutter_checks',
          'affected_suite_passed', 'preexisting_failure_count', 'apks')}, indent=2))


if __name__ == '__main__':
    main()
