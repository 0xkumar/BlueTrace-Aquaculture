"""Verify the category-scoped Store release and its update compatibility."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.16', 325
STEM = f'BlueTrace-{VERSION}'
EXPECTED_CHANGED = sorted('apps/mobile_flutter/' + name for name in [
    'lib/features/farmer/inventory_screen.dart',
    'lib/features/farmer/inventory_stock_view.dart',
    'pubspec.yaml',
])


def failures(log):
    result = set(re.findall(r'/test/([^\n]+) \[E\]', log))
    # A single-file run omits its path on progress lines, but includes it in
    # the final failure summary.
    if 'Failing tests:\n' in log:
        for line in log.split('Failing tests:\n', 1)[1].splitlines():
            if line.startswith('  /') and '/test/' in line:
                result.add(line.split('/test/', 1)[1].strip())
    return sorted(result)


def store_results():
    """Count the Store subset from the completed full test runner event stream."""
    path = RELEASE / f'{STEM}-full-events.jsonl'
    events = [json.loads(line) for line in path.read_text().splitlines() if line.strip()]
    assert events[-1]['type'] == 'done', 'Test event stream did not finish'
    suites, tests = {}, {}
    result = {'event_log': path.name, 'scope': 'Store, warehouse and inventory test files',
              'passed': 0, 'skipped': 0, 'failed': 0}
    for event in events:
        if event['type'] == 'suite':
            suites[event['suite']['id']] = Path(event['suite']['path']).name
        elif event['type'] == 'testStart':
            tests[event['test']['id']] = event['test']
        elif event['type'] == 'testDone' and not event['hidden']:
            test = tests[event['testID']]
            name = suites[test['suiteID']]
            if 'store' not in name and not name.startswith(('warehouse', 'inventory')):
                continue
            key = 'skipped' if event['skipped'] else 'passed' if event['result'] == 'success' else 'failed'
            result[key] += 1
    assert result['passed'] > 0 and result['failed'] == 0, result
    save(RELEASE / f'{STEM}-store-results.json', result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        save(RELEASE / f'{STEM}-source-snapshot.json', inputs())
        save(RELEASE / f'{STEM}-test-source-snapshot.json', hashes((MOBILE / 'test').rglob('*')))
        save(RELEASE / f'{STEM}-database-source-snapshot.json', hashes((ROOT / 'supabase/migrations').glob('*.sql')))
        print('Recorded application, test and migration inputs.')
        return

    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'Application inputs changed during build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert database == json.loads((RELEASE / 'BlueTrace-1.8.15-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.15-build-verification.json').read_text())
    assert hashlib.sha256((RELEASE / previous['database_update_file']).read_bytes()).hexdigest() == previous['database_update_sha256']
    changed = sorted(k for k in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(k) != previous['source_sha256'].get(k))
    assert changed == EXPECTED_CHANGED, changed
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    focused = store_results()
    captures = passing_tests(RELEASE / f'{STEM}-category-tests.log')
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    full_failures = failures(full)
    baseline = set()
    baseline_logs = []
    for path in sorted(RELEASE.glob(f'{STEM}-baseline-*-tests.log')):
        baseline.update(failures(path.read_text()))
        baseline_logs.append(path.name)
    assert set(full_failures) <= baseline, f'New full-suite failures: {set(full_failures) - baseline}'
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', full)
    assert counts, 'Full regression suite did not finish'
    assert int(counts[3] or 0) == len(full_failures)
    baseline_root = Path((RELEASE / f'{STEM}-baseline-root.txt').read_text().strip())
    previous_tests = json.loads((RELEASE / 'BlueTrace-1.8.15-test-source-snapshot.json').read_text())
    baseline_libraries = {
        name: value for name, value in previous['source_sha256'].items()
        if name.startswith('apps/mobile_flutter/lib/')
    }
    for name, expected in {**baseline_libraries, **previous_tests}.items():
        file = baseline_root / Path(name).relative_to('apps/mobile_flutter')
        assert hashlib.sha256(file.read_bytes()).hexdigest() == expected, name
    baseline_source = {'previous_version': '1.8.15',
                       'library_files_checked': len(baseline_libraries),
                       'test_files_checked': len(previous_tests),
                       'all_inputs_match_previous_release': True}
    save(RELEASE / f'{STEM}-baseline-source-verification.json', baseline_source)
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    assert config['APP_ENV'] == 'production' and all(config.values())

    def permissions(apk):
        return sorted(line for line in subprocess.check_output(
            [str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines()
            if line.startswith('uses-permission'))

    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-store-category-flow-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        prior = next(apk for apk in previous['apks'] if apk['abi'] == abi)
        old_path = RELEASE / prior['file']
        old, old_compiled = inspect(old_path, abi)
        assert meta['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old['version_code']
        assert meta['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable'] and meta['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(config[key].encode() in compiled and config[key].encode() in old_compiled
                   for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
        for marker in ['Try a brand or product name in this category.',
                       'warehouse-store-value', 'Select Category']:
            assert any(marker.encode(encoding) in compiled for encoding in ['utf-8', 'utf-16le']), marker
        assert permissions(target) == permissions(old_path)
        meta.update(certificate_matches_previous=True, update_version_increased=True,
                    production_configuration_matches_previous=True, permissions_unchanged=True)
        apks.append(meta)
    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Store category tiles scope warehouse stock and prefill the editable record category; direct additions remain unselected.',
        'source_sha256': snapshot, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed,
        'focused_tests': focused, 'native_capture_tests': captures,
        'full_suite': {'passed': int(counts[1]), 'skipped': int(counts[2] or 0), 'failed': int(counts[3] or 0)},
        'preexisting_failures_reproduced_on_before_change_code': full_failures,
        'baseline_logs': baseline_logs, 'new_full_suite_failures': [],
        'baseline_source_verification': baseline_source,
        'flutter_analysis': 'No issues found',
        'visual_evidence': 'preview/store-category-flow-implemented-20261214',
        'additional_database_migration_required': False,
        'previous_database_update_unchanged': True,
        'production_database_modified': False,
        'runtime_dependencies_changed': False, 'permissions_unchanged': True,
        'physical_device_installation_tested': False,
        'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    print(json.dumps({key: report[key] for key in [
        'version', 'focused_tests', 'native_capture_tests', 'full_suite',
        'new_full_suite_failures', 'apks',
    ]}, indent=2))


if __name__ == '__main__':
    main()
