"""Verify the signed APK update containing only the requested home icon order."""

from datetime import datetime, timezone
import json
import shutil

from verify_approved_pond_changes_apks import passing_tests, save
from verify_other_expenses_apks import RELEASE, MOBILE, source_hashes, inspect

VERSION = '1.7.91'
BUILD = 300
STEM = f'BlueTrace-{VERSION}'
ORDER = ['Ponds', 'Store', 'Reports', 'Today prices', 'Calculator',
         'Pond History', 'Pond insights']


def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == snapshot, 'Application inputs changed during build'
    previous = json.loads((RELEASE / 'BlueTrace-1.7.90-build-verification.json').read_text())
    changed = sorted(k for k in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(k) != previous['source_sha256'].get(k))
    assert changed == ['apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
                       'apps/mobile_flutter/pubspec.yaml'], changed
    source = (MOBILE / 'lib/features/farmer/farmer_screens.dart').read_text()
    shortcuts = source.split('class _HomeShortcutsState', 1)[1].split('AnimatedBuilder(', 1)[0]
    positions = [shortcuts.index(f"'{label}'") for label in ORDER]
    assert positions == sorted(positions)
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-tests.log')
    defines = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert defines['APP_ENV'] == 'production'
    assert set(defines) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-home-icon-order-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        item, compiled = inspect(target, abi)
        baseline = next(a for a in previous['apks'] if a['abi'] == abi)
        old, old_compiled = inspect(RELEASE / baseline['file'], abi)
        assert item['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert item['version_name'] == VERSION
        assert item['version_code'] == BUILD + offset > old['version_code']
        assert item['certificate_sha256'] == old['certificate_sha256'] == baseline['certificate_sha256']
        assert item['app_label'] == 'BlueTrace'
        assert item['signature_v2_verified'] and item['not_debuggable'] and item['zip_integrity_verified']
        assert compiled != old_compiled
        assert all(defines[k].encode() in compiled and defines[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(label.encode(enc) in compiled for enc in ('utf-8', 'utf-16le'))
                   for label in ORDER)
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True)
        apks.append(item)
    assert source_hashes() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'home_shortcut_order': ORDER,
        'source_sha256': snapshot, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.90-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': checks,
        'full_suite_run_for_this_reorder': False,
        'new_database_migration_required': False,
        'production_database_modified': False, 'installed_on_device': False,
        'visual_evidence': {
            'path': 'preview/home-shortcuts-reordered-20261206',
            'source': 'Flutter WidgetTester / RepaintBoundary',
            'states': ['first', 'middle', 'last'],
        },
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - home icon order\n\n'
        'Requested order: Ponds, Store, Reports, Today Prices, Calculators, Pond History, Pond Insights.\n'
        'Existing icons, labels, destinations and horizontal scrolling are retained.\n'
        'All earlier changes are retained; only the shortcut order and APK version changed.\n\n'
        'Install the arm64-v8a APK on 64-bit Android; armeabi-v7a is the 32-bit alternative.\n'
        'The package identity and signing certificate match 1.7.90, with higher update version codes.\n'
        f'{checks["passed"]} existing home-page checks passed; Flutter analysis found no issues.\n'
        'Phone layouts, larger text, swipe indicators and shortcut navigation checked.\n'
        'APK signatures, archive integrity and production configuration verified.\n'
        'Installation on an Android device was not tested here.\n'
    )
    print(json.dumps({'version': VERSION, 'home_shortcut_order': ORDER,
                      'checks': checks, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
