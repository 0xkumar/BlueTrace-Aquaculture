"""Verify All pond ordering that cannot be overridden by a saved sort."""

from datetime import datetime, timezone
import json
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions

VERSION, BUILD = '1.8.25', 334
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application changed during build'
    before = json.loads((RELEASE / 'ui-rollback/1.8.25-before-fixed-all-order/application-inputs.json').read_text())
    changed = sorted(key for key in set(source) | set(before) if source.get(key) != before.get(key))
    assert changed == [
        'apps/mobile_flutter/lib/core/domain/pond_list_sort.dart',
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_list_controls.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', tests)
    assert passed and '[E]' not in tests
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-all-ponds-order-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.24-pond-defaults-navigation-live-{abi}.apk'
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
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Your Ponds > All always shows Running (DOC descending, alphabetical name ties), then Preparation, then Ready, regardless of saved sorting.',
        'all_sort_control': 'Fixed DOC; saved sort remains available in other views.',
        'name_tie_order': 'Trimmed case-insensitive alphabetical A-Z, then stable pond ID for equal names.',
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True, 'affected_checks_passed': int(passed[1]),
        'flutter_analysis': 'No issues found', 'new_database_migration_required': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'full_suite_repeated': False, 'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION}\n\n' + report['change'] + '\n'
        'No reset is required for a previously saved Pond Name sort.\n'
        'All displays a fixed DOC sort; other views retain their sorting preference.\n'
        f'{int(passed[1])} affected Flutter checks passed; static analysis found no issues.\n'
        'Signing certificate, package, increasing versions, APK integrity and backend configuration verified.\n'
        'Install over the existing app. No new SQL is required.\n'
        'Physical-device installation and the full project test suite were not tested.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(passed[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
