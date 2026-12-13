"""Verify the footer-only pond expense release and upgrade compatibility."""

from datetime import datetime, timezone
import json
import shutil
import subprocess
import zipfile

from verify_approved_pond_changes_apks import hashes, save, passing_tests
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.13', 322
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source == inputs(), 'Application inputs changed during build'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert hashes((ROOT / 'supabase/migrations').glob('*.sql')) == json.loads(
        (RELEASE / 'BlueTrace-1.8.7-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.12-build-verification.json').read_text())
    changed = sorted(path for path in set(source) | set(previous['source_sha256'])
                     if source.get(path) != previous['source_sha256'].get(path))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/store_monthly_consumption_view.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    checks = passing_tests(RELEASE / f'{STEM}-tests.log')
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    assert 'All tests passed!' in (RELEASE / f'{STEM}-visual-checks.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-expense-footer-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        old_apk = next(apk for apk in previous['apks'] if apk['abi'] == abi)
        old_meta, old_compiled = inspect(RELEASE / old_apk['file'], abi)
        assert meta['package'] == old_meta['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old_meta['version_code']
        assert meta['certificate_sha256'] == old_meta['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable']
        assert meta['app_label'] == 'BlueTrace' and compiled != old_compiled
        assert all(config[key].encode() in compiled and config[key].encode() in old_compiled
                   for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
        for marker in ['All categories', 'store-pond-category-selector', 'store-pond-month-selector',
                       'Known category expenses', 'store-pond-month-entry-',
                       'store-pond-month-footer-total', 'Discussion Sans']:
            assert any(marker.encode(encoding) in compiled
                       for encoding in ['utf-8', 'utf-16le']), marker
        assert all('store-pond-month-total'.encode(encoding) not in compiled
                   for encoding in ['utf-8', 'utf-16le']), 'Removed top total remains in APK'
        with zipfile.ZipFile(target) as archive:
            assert archive.read('assets/flutter_assets/assets/fonts/NotoSans-Medium.ttf') == (
                MOBILE / 'assets/fonts/NotoSans-Medium.ttf').read_bytes()
        def permissions(path):
            return sorted(line for line in subprocess.check_output(
                [str(SDK / 'aapt2'), 'dump', 'permissions', str(path)], text=True).splitlines()
                if line.startswith('uses-permission'))
        assert permissions(target) == permissions(RELEASE / old_apk['file'])
        meta.update(certificate_matches_previous=True, medium_font_matches_source=True,
                    production_configuration_matches_previous=True, permissions_unchanged=True)
        apks.append(meta)
    assert source == inputs()
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': source, 'changed_application_inputs': changed,
        'source_unchanged_during_build': True, 'focused_tests': checks,
        'flutter_analysis': 'No issues found',
        'visual_evidence': 'preview/pond-monthly-expenses-footer-only-20261213',
        'product_usage_feature_implemented': False,
        'product_usage_design_preview': 'preview/product-usage-designs-20261213',
        'additional_database_migration_required': False,
        'required_existing_database_update': 'BlueTrace-1.8.7-database-update.sql',
        'production_database_modified': False,
        'dependencies_unchanged': True, 'permissions_unchanged': True,
        'physical_device_installation_tested': False, 'apks': apks,
        'native_emulator_verification': 'Unavailable: no connected device, configured AVD or installed system image',
        'visual_review': 'Widget renders ready; native platform capture signoff remains unverified',
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Single bottom total and clearer product names\n\n'
        'Pond Consumption shows its total once, after the final expense.\n'
        'The repeated top total is removed. Category and month filters are retained.\n'
        'Product names are slightly larger, dates and amounts clearer, and category details smaller and darker.\n'
        'The selected category filters the expense list and total, preserving unknown prices and credits.\n'
        'Product usage search is a separate design preview and is not implemented in this APK.\n\n'
        'No additional database update is required beyond the existing BlueTrace 1.8.7 database update.\n'
        'Includes prior updates and retains the package, signing certificate and production backend.\n'
        f"{checks['passed']} focused checks passed; Dart analysis found no issues.\n"
        'Phone, narrow, enlarged text, tablet, month and category dropdowns, and selected category renders reviewed.\n'
        'Physical device installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': checks, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
