"""Verify the compact Expenses UI release against BlueTrace 1.7.37."""

import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.38'
BUILD = 247
VARIANT = 'compact-expenses'
PREVIOUS_VERSION = '1.7.37'
PREVIOUS_VARIANT = 'other-expenses'
SNAPSHOT = Path('/tmp/bluetrace-1.7.38-source.json')
DEFINES = Path('/tmp/bluetrace-other-expenses-defines.json')
CHANGE = 'Compact Other Expenses cards: side-by-side type and amount on regular phone widths, single-line expanding note, full Feed-style outline and background.'
VISUAL_DIRECTORY = 'preview/other-expenses-compact-implemented'
IMPLEMENTATION_MARKERS = (
    'Other Expenses', 'Add Other Expense', 'Choose type',
    'save_other_expense_inputs', 'delete_other_expense_input',
    'total-other-expenses',
)
DATABASE_PREREQUISITE = 'BlueTrace-1.7.37-database-update.sql remains required for live Expenses if not already applied.'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
        print(f'Recorded application inputs for BlueTrace {VERSION}.')
        return
    before = json.loads(SNAPSHOT.read_text())
    assert before == source_hashes(), 'Application source changed during build'
    tests = (RELEASE / f'BlueTrace-{VERSION}-tests.log').read_text()
    count = int(re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', tests).group(1))
    assert '[E]' not in tests, 'Regression tests failed'
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    configuration = json.loads(DEFINES.read_text())
    assert configuration.get('APP_ENV') == 'production'
    public_config = [configuration[key].encode() for key in (
        'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    assert all(public_config), 'Live configuration missing'
    results = []
    for abi, expected_code in [('arm64-v8a', 2000 + BUILD), ('armeabi-v7a', 1000 + BUILD)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'BlueTrace-{VERSION}-{VARIANT}-live-{abi}.apk'
        shutil.copy2(built, target)
        result, compiled = inspect(target, abi)
        previous, old_compiled = inspect(
            RELEASE / f'BlueTrace-{PREVIOUS_VERSION}-{PREVIOUS_VARIANT}-live-{abi}.apk', abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == expected_code > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        assert all(any(marker.encode(encoding) in compiled for encoding in (
            'utf-8', 'utf-16le')) for marker in IMPLEMENTATION_MARKERS
            ), 'Requested implementation missing from compiled application'
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': CHANGE,
        'source_unchanged_during_build': True, 'source_sha256': before,
        'regression_checks_passed': count, 'flutter_analysis': 'No issues found',
        'visual_evidence': f'{VISUAL_DIRECTORY}: actual Flutter widget renders; no Android device or emulator was available.',
        'additional_database_migration_required': False,
        'database_prerequisite': DATABASE_PREREQUISITE,
        'production_database_modified': False, 'installed_on_device': False,
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(
        json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results))
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count,
                      'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
