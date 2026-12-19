"""Verify the Farm Activity APKs and compatibility with the previous update."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import changed, contains, hashes

VERSION, BUILD = '1.8.41', 350
STEM = f'BlueTrace-{VERSION}'


def snapshot(suffix, value):
    path = RELEASE / f'{STEM}-{suffix}.json'
    path.write_text(json.dumps(value, indent=2) + '\n')


def read_snapshot(suffix):
    return json.loads((RELEASE / f'{STEM}-{suffix}.json').read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        snapshot('source-snapshot', source_hashes())
        snapshot('test-source-snapshot', hashes(MOBILE / 'test'))
        snapshot('database-source-snapshot', hashes(ROOT / 'supabase/migrations'))
        print(f'Recorded application, test and database inputs for {VERSION}.')
        return

    source = read_snapshot('source-snapshot')
    assert source == source_hashes(), 'Application changed during build'
    assert read_snapshot('test-source-snapshot') == hashes(MOBILE / 'test')
    database = hashes(ROOT / 'supabase/migrations')
    assert read_snapshot('database-source-snapshot') == database
    assert database == json.loads((RELEASE / 'BlueTrace-1.8.40-database-source-snapshot.json').read_text())
    log = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', log)
    assert passed and '[E]' not in log, log[-2000:]
    assert int(passed[1]) == 86
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    for removed in [
        'lib/features/support/expert_screens.dart',
        'lib/features/support/guide_articles.dart',
        'lib/core/data/expert_repository.dart',
    ]:
        assert not (MOBILE / removed).exists(), removed
    for path in (MOBILE / 'lib').rglob('*.dart'):
        assert 'Farm Guide' not in path.read_text(), str(path)

    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        meta, compiled = inspect(built, abi)
        previous_path = RELEASE / f'BlueTrace-1.8.40-partial-farm-value-live-{abi}.apk'
        previous, old_compiled = inspect(previous_path, abi)
        assert meta['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > previous['version_code']
        assert meta['certificate_sha256'] == previous['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable']
        assert meta['app_label'] == 'BlueTrace'
        assert permissions(built) == permissions(previous_path)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in [
            'Farm Activity', 'All Pond Activity', 'Store Activity',
            'farm-activity-filter', 'farm-activity-search',
            'Load older activity', 'get_pond_activity', 'get_store_activity',
            '/farmer/today-prices',
        ]:
            assert contains(compiled, marker), marker
        assert not contains(compiled, 'Farm Guide')
        target = RELEASE / f'{STEM}-farm-activity-live-{abi}.apk'
        shutil.copy2(built, target)
        assert hashlib.sha256(target.read_bytes()).hexdigest() == meta['sha256']
        meta.update(file=target.name, certificate_matches_previous=True,
                    version_code_exceeds_previous=True, permissions_unchanged=True,
                    production_configuration_matches_previous=True,
                    farm_activity_implementation_verified=True,
                    farm_guide_label_absent=True)
        results.append(meta)

    assert source == source_hashes(), 'Application changed during verification'
    prior_source = json.loads((RELEASE / 'BlueTrace-1.8.40-source-snapshot.json').read_text())
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Farm Activity replaces Prices in the second farmer bottom navigation tab.',
            'Pond and Store history combine with simple source and product filters, search and original detail views.',
            'Prices replaces Farm Guide in the Home tools grid.',
            'Farm Guide screens, articles, loader, routes and admin publisher removed.',
        ],
        'changed_application_inputs': changed(prior_source, source),
        'source_sha256': source, 'source_unchanged_during_build': True,
        'affected_flutter_tests_passed': int(passed[1]),
        'flutter_analysis': 'No issues found',
        'earlier_full_suite': {
            'passed': 2608, 'skipped': 72, 'failed': 5,
            'resolution': 'Five outdated Store action selectors corrected; all 58 tests in both affected files subsequently passed, and are included in this release check.',
            'full_suite_repeated_after_selector_fix': False,
        },
        'new_database_migration_required': False,
        'hosted_database_modified': False,
        'physical_device_installation_tested': False,
        'apks': results,
    }
    snapshot('build-verification', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} — Farm Activity\n\n' + '\n'.join(report['changes']) + '\n\n'
        'Install arm64-v8a over the existing app on most Android phones. Use armeabi-v7a for older 32-bit phones.\n'
        'Package and signing identity match version 1.8.40; version codes increase. No new SQL update is required.\n'
        '86 focused Flutter tests, static analysis, signing, permissions, APK integrity and production configuration verified.\n'
        'Physical-device installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'tests_passed': int(passed[1]), 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
