"""Verify the approved Pond Activity sorting and feed-session APK update."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions

VERSION, BUILD = '1.8.30', 339
STEM = f'BlueTrace-{VERSION}'
BEFORE = RELEASE / 'ui-rollback/1.8.30-before-pond-activity-sort'


def hashes(directory):
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(directory.rglob('*')) if p.is_file()}


def changed(before, after):
    return sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k))


def passed_checks(name):
    log = (RELEASE / f'{STEM}-{name}.log').read_text()
    match = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', log)
    assert match and '[E]' not in log, log[-2000:]
    return int(match[1])


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application source changed during build'
    edits = changed(json.loads((BEFORE / 'application-inputs.json').read_text()), source)
    assert edits == sorted('apps/mobile_flutter/' + p for p in [
        'lib/core/domain/pond_activity.dart',
        'lib/features/farmer/pond_activity_screen.dart', 'pubspec.yaml',
    ]), edits
    tests = hashes(MOBILE / 'test')
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    test_edits = changed(json.loads((BEFORE / 'tests-inputs.json').read_text()), tests)
    assert test_edits == sorted('apps/mobile_flutter/test/' + p for p in [
        'fixtures/pond_activity.dart', 'pond_activity_screen_test.dart',
        'pond_activity_sort_test.dart',
    ]), test_edits
    database = hashes(ROOT / 'supabase/migrations')
    assert database == json.loads((BEFORE / 'database-inputs.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    tests_passed = passed_checks('affected-tests')
    native_passed = passed_checks('native-ui-checks')
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-activity-sort-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        old_apk = RELEASE / f'BlueTrace-1.8.29-pond-activity-live-{abi}.apk'
        previous, old_compiled = inspect(old_apk, abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(old_apk)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ['get_pond_activity', 'Pond Activity', 'Sort by',
                       'activity-sort-dropdown', 'Ponds', 'Time', 'session_number',
                       'session_label', 'Load older activity']:
            assert any(marker.encode(e) in compiled for e in ['utf-8', 'utf-16le', 'latin-1']), marker
        with zipfile.ZipFile(target) as current, zipfile.ZipFile(old_apk) as old:
            assert current.read('assets/flutter_assets/FontManifest.json') == old.read(
                'assets/flutter_assets/FontManifest.json')
        result.update(certificate_matches_previous=True, permissions_unchanged=True,
                      production_configuration_matches_previous=True,
                      compiled_implementation_markers_present=True,
                      font_manifest_unchanged=True)
        results.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Right-aligned dropdown has Ponds (default) and Time; selections apply immediately.',
            'Each date has a continuous table with rows ordered by pond or time; no pond group headings.',
            'Feed rows show the saved feed session, including edits/deletions; other categories are unchanged.',
            'Existing Store Activity text sizes, weights and colors are preserved and compared in native widget checks.',
            'Sorting copies the data without changing chronological pagination cursors, refresh or record details.',
        ],
        'changed_application_inputs': edits, 'changed_test_inputs': test_edits,
        'source_sha256': source, 'source_unchanged_during_build': True,
        'focused_tests_passed': tests_passed, 'native_ui_checks_passed': native_passed,
        'total_checks_passed': tests_passed + native_passed,
        'flutter_analysis': 'No issues found',
        'database_migrations_unchanged': True,
        'new_database_migration_required': False,
        'existing_database_prerequisite': '202612150004_pond_activity.sql (from BlueTrace 1.8.29)',
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'visual_evidence': 'preview/pond-activity-sort-implemented-20261216',
        'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Pond Activity sorting and feed sessions\n\n'
        + '\n'.join(report['changes']) + '\n\n'
        'Install the arm64-v8a APK over the existing app on most phones. '
        'Use armeabi-v7a for an older 32-bit device. Package and signing identity match the previous version.\n'
        'No additional SQL update is required for this release. The existing Pond Activity SQL from 1.8.29 '
        'must already be installed for activity to load. No live backend changes were made.\n'
        f'{tests_passed} focused tests and {native_passed} rendered UI checks passed; analysis found no issues. '
        'Native checks cover both 390px and 320px layouts, dropdown selection, grouping and Store text style parity.\n'
        'APK signatures, versions, archive integrity, permissions, backend configuration and source hashes verified. '
        'Physical-device installation and the full project test suite were not run.\n'
    )
    print(json.dumps({'version': VERSION, 'checks_passed': report['total_checks_passed'],
                      'new_sql_required': False, 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
