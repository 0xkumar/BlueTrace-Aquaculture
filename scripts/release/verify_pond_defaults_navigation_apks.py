"""Verify requested pond defaults, farm metrics and navigation position updates."""

from datetime import datetime, timezone
import json
import re
import shutil
import subprocess

from verify_other_expenses_apks import MOBILE, RELEASE, SDK, inspect, source_hashes

VERSION, BUILD = '1.8.24', 333
STEM = f'BlueTrace-{VERSION}'


def permissions(apk):
    return sorted(line for line in subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines()
        if line.startswith('uses-permission'))


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application changed during build'
    before = json.loads((RELEASE / 'ui-rollback/1.8.24-before-pond-defaults-navigation/application-inputs.json').read_text())
    changed = sorted(key for key in set(source) | set(before) if source.get(key) != before.get(key))
    assert changed == [
        'apps/mobile_flutter/lib/core/data/pond_list_preferences.dart',
        'apps/mobile_flutter/lib/core/domain/pond_list_sort.dart',
        'apps/mobile_flutter/lib/core/widgets/role_nav.dart',
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/lib/features/farmer/inventory_screen.dart',
        'apps/mobile_flutter/lib/features/farmer/today_prices_screen.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', tests)
    assert passed and '[E]' not in tests, 'Affected tests failed'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-defaults-navigation-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.23-create-pond-location-live-{abi}.apk'
        prior, old_compiled = inspect(prior_path, abi)
        assert metadata['package'] == prior['package'] == 'com.aqualedger.aqualedger_mobile'
        assert metadata['version_name'] == VERSION
        assert metadata['version_code'] == BUILD + offset > prior['version_code']
        assert metadata['certificate_sha256'] == prior['certificate_sha256']
        assert metadata['signature_v2_verified'] and metadata['not_debuggable']
        assert metadata['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(prior_path)
        assert compiled != old_compiled
        for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'):
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ('all,running,starred', 'all,running,preparation',
                       'all,running,ready', 'pond-primary-tab-',
                       'Est. farm value', '/farmer/today-prices', '/farmer/inventory',
                       'pond-overview-start-cycle', 'create_pond_with_location_text'):
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Your Ponds defaults: All, Running, Starred; selected other view replaces only the third tab and persists.',
            'Default DOC order: Running by descending DOC and natural name ties, then Preparation, then Ready.',
            'Pond History starts on All once after update, then remembers subsequent selections.',
            'Estimated farm value no longer opens an explanation popup; calculation retained.',
            'Prices replaces Store in bottom navigation; Farm tools order is Ponds, Store, Pond History, Reports.',
        ],
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True, 'affected_checks_passed': int(passed[1]),
        'flutter_analysis': 'No issues found', 'new_database_migration_required': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'full_suite_repeated': False,
        'known_unrelated_test_limitation': 'An earlier expanded navigation check hit the existing stale Pond Economics overview-action test. That action was already absent before these changes; its test and production flow were left unchanged.',
        'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION}\n\n' + '\n'.join(report['changes']) + '\n\n'
        f'{int(passed[1])} affected Flutter checks passed; static analysis found no issues.\n'
        'Signing certificate, package, increasing versions, APK integrity and backend configuration verified.\n'
        'Install over the existing app to retain local records. These changes require no new SQL.\n'
        'Physical-device installation and the full project test suite were not tested.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(passed[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
