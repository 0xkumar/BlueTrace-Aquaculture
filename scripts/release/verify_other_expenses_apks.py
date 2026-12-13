"""Verify the Other Expenses release against the preceding signed release."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[2]
MOBILE = ROOT / 'apps/mobile_flutter'
RELEASE = ROOT / 'release'
SDK = Path('/home/kumar/Android/Sdk/build-tools/36.1.0')
JAVA = Path('/home/kumar/Downloads/android-studio/jbr')
ENV = dict(os.environ, JAVA_HOME=str(JAVA), PATH=f'{JAVA}/bin:' + os.environ['PATH'])
VERSION = '1.7.37'
BUILD = 246
SNAPSHOT = Path('/tmp/bluetrace-1.7.37-source.json')
DEFINES = Path('/tmp/bluetrace-other-expenses-defines.json')


def source_hashes():
    paths = list((MOBILE / 'lib').rglob('*.dart'))
    paths += [p for p in (MOBILE / 'assets').rglob('*') if p.is_file()]
    paths += [p for p in (MOBILE / 'android/app/src').rglob('*') if p.is_file()]
    paths += [MOBILE / name for name in (
        'pubspec.yaml', 'pubspec.lock', 'android/build.gradle.kts',
        'android/settings.gradle.kts', 'android/gradle.properties',
        'android/app/build.gradle.kts',
    )]
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(set(paths))}


def inspect(apk, abi):
    badging = subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'badging', str(apk)], text=True)
    package, code, version = re.search(
        r"package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'",
        badging).groups()
    signing = subprocess.check_output(
        [str(SDK / 'apksigner'), 'verify', '--verbose', '--print-certs', str(apk)],
        text=True, env=ENV)
    certificate = re.search(
        r'Signer #1 certificate SHA-256 digest: ([0-9a-f]+)', signing).group(1)
    with zipfile.ZipFile(apk) as archive:
        assert archive.testzip() is None, 'Corrupt APK archive'
        compiled = archive.read(f'lib/{abi}/libapp.so')
        assert archive.read('assets/flutter_assets/assets/fonts/Manrope-Variable.ttf') == (
            MOBILE / 'assets/fonts/Manrope-Variable.ttf').read_bytes()
    return {
        'file': apk.name, 'abi': abi, 'package': package,
        'version_name': version, 'version_code': int(code),
        'bytes': apk.stat().st_size,
        'sha256': hashlib.sha256(apk.read_bytes()).hexdigest(),
        'certificate_sha256': certificate,
        'signature_v2_verified': 'Verified using v2 scheme (APK Signature Scheme v2): true' in signing,
        'not_debuggable': 'application-debuggable' not in badging,
        'app_label': re.search(r"application-label:'([^']+)'", badging).group(1),
        'zip_integrity_verified': True,
        'font_matches_source': True,
    }, compiled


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
    count = int(re.search(r'\+(\d+): All tests passed!', tests).group(1))
    assert '[E]' not in tests, 'Regression tests failed'
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    assert 'PASS Other Expenses:' in (RELEASE / f'BlueTrace-{VERSION}-database-tests.log').read_text()
    migration = ROOT / 'supabase/migrations/202611220001_daily_other_expenses.sql'
    update = RELEASE / f'BlueTrace-{VERSION}-database-update.sql'
    assert migration.read_bytes() == update.read_bytes()
    configuration = json.loads(DEFINES.read_text())
    assert configuration.get('APP_ENV') == 'production'
    public_config = [configuration[key].encode() for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    assert all(public_config), 'Live configuration missing'
    results = []
    for abi, expected_code in [('arm64-v8a', 2000 + BUILD), ('armeabi-v7a', 1000 + BUILD)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'BlueTrace-{VERSION}-other-expenses-live-{abi}.apk'
        shutil.copy2(built, target)
        result, compiled = inspect(target, abi)
        previous, old_compiled = inspect(RELEASE / f'BlueTrace-1.7.36-pond-unified-live-{abi}.apk', abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == expected_code > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')) for marker in (
            'Other Expenses', 'Add Other Expense', 'save_other_expense_inputs',
            'get_other_expense_input', 'delete_other_expense_input',
            'total-other-expenses', 'other-expenses-total-amount',
        )), 'Expense implementation missing from compiled application'
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Other Expenses in Daily Inputs with repeatable editable cards and a static, date-grouped Pond History view.',
        'source_unchanged_during_build': True, 'source_sha256': before,
        'regression_checks_passed': count, 'flutter_analysis': 'No issues found',
        'visual_evidence': 'preview/other-expenses-implemented: actual Flutter widget renders; not installed-device captures.',
        'database_validation': 'Isolated local Postgres; atomic saves, retry safety, stale revisions, access, date/cycle isolation, deletion, history and financial totals.',
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'additional_database_migration_required': True,
        'production_database_modified': False, 'installed_on_device': False,
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results) +
        f"{report['database_update_sha256']}  {update.name}\n")
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count, 'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
