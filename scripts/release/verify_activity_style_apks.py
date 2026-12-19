"""Verify the matching activity typography and Store Activity update APKs."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import changed, contains, hashes

VERSION, BUILD = '1.8.42', 351
STEM = f'BlueTrace-{VERSION}'


def save(suffix, value):
    (RELEASE / f'{STEM}-{suffix}.json').write_text(json.dumps(value, indent=2) + '\n')


def read(suffix):
    return json.loads((RELEASE / f'{STEM}-{suffix}.json').read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    if parser.parse_args().snapshot:
        save('source-snapshot', source_hashes())
        save('test-source-snapshot', hashes(MOBILE / 'test'))
        save('database-source-snapshot', hashes(ROOT / 'supabase/migrations'))
        print(f'Recorded build inputs for {VERSION}.')
        return

    source = read('source-snapshot')
    assert source == source_hashes(), 'Application changed during build'
    assert read('test-source-snapshot') == hashes(MOBILE / 'test')
    database = hashes(ROOT / 'supabase/migrations')
    assert read('database-source-snapshot') == database
    assert database == json.loads((RELEASE / 'BlueTrace-1.8.41-database-source-snapshot.json').read_text())
    previous_source = json.loads((RELEASE / 'BlueTrace-1.8.41-source-snapshot.json').read_text())
    edits = changed(previous_source, source)
    assert edits == sorted('apps/mobile_flutter/' + path for path in [
        'lib/features/farmer/farm_activity_screen.dart',
        'lib/features/farmer/inventory_design.dart',
        'lib/features/farmer/inventory_screen.dart',
        'lib/features/farmer/store_activity_screen.dart', 'pubspec.yaml',
    ]), edits
    log = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+): All tests passed!', log)
    assert passed and '[E]' not in log and int(passed[1]) == 110
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    assert "title: 'Store Activity'" in (MOBILE / 'lib/features/farmer/store_activity_screen.dart').read_text()
    assert "PopupMenuItem(value: 'activity', child: Text('Store Activity'))" in (MOBILE / 'lib/features/farmer/inventory_screen.dart').read_text()
    farm = (MOBILE / 'lib/features/farmer/farm_activity_screen.dart').read_text()
    assert 'return InventoryPage(' in farm
    assert 'pondActivityAppearance(' in farm and 'storeActivityAppearance(' in farm
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        meta, compiled = inspect(built, abi)
        old_path = RELEASE / f'BlueTrace-1.8.41-farm-activity-live-{abi}.apk'
        old, old_compiled = inspect(old_path, abi)
        assert meta['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old['version_code']
        assert meta['certificate_sha256'] == old['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable']
        assert meta['app_label'] == 'BlueTrace'
        assert permissions(built) == permissions(old_path)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ['Farm Activity', 'Store Activity', 'All Pond Activity',
                       'farm-activity-filter', 'farm-activity-search',
                       'get_pond_activity', 'get_store_activity']:
            assert contains(compiled, marker), marker
        assert not contains(compiled, 'Farm Guide')
        target = RELEASE / f'{STEM}-activity-style-live-{abi}.apk'
        shutil.copy2(built, target)
        assert hashlib.sha256(target.read_bytes()).hexdigest() == meta['sha256']
        meta.update(file=target.name, certificate_matches_previous=True,
                    permissions_unchanged=True, production_configuration_matches_previous=True,
                    version_code_exceeds_previous=True)
        results.append(meta)
    assert source == source_hashes()
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Farm Activity shares the Pond/Store Activity page header and subtitle typography.',
            'Action text weight and neutral dropdown text/arrows match the reference screens; existing shared Add/Edit/Delete colours retained.',
            'Store menu item and page title renamed to Store Activity.',
        ],
        'changed_application_inputs': edits, 'source_sha256': source,
        'source_unchanged_during_build': True, 'affected_flutter_tests_passed': 110,
        'flutter_analysis': 'No issues found',
        'native_render_evidence': 'preview/activity-style-aligned-20261219',
        'new_database_migration_required': False,
        'physical_device_installation_tested': False,
        'full_suite_repeated_for_this_style_change': False, 'apks': results,
    }
    save('build-verification', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION}\n\n' + '\n'.join(report['changes']) + '\n\n'
        'Install arm64-v8a over the existing app on most phones; armeabi-v7a is for older 32-bit phones.\n'
        'Signing identity and package match 1.8.41; version codes increase. No new SQL update is needed.\n'
        '110 focused checks, static analysis, native widget renders and APK integrity/signing/configuration checks passed.\n'
        'Physical-device installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'tests_passed': 110, 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
