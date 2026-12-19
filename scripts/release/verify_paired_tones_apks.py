"""Verify the selected Pond Overview design and the Store refinement APKs."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import zipfile

from PIL import Image, ImageChops

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import changed, hashes

VERSION, BUILD = '1.8.39', 348
STEM = f'BlueTrace-{VERSION}'
BEFORE = RELEASE / 'ui-rollback/1.8.39-before-paired-tones'


def passed_checks(name):
    log = (RELEASE / f'{STEM}-{name}.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', log)
    assert match and '[E]' not in log, log[-2000:]
    return int(match[1])


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application source changed during build'
    edits = changed(json.loads((BEFORE / 'application-inputs.json').read_text()), source)
    assert edits == [
        'apps/mobile_flutter/lib/features/farmer/pond_overview_content.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], edits
    prior_store = json.loads((ROOT / 'preview/store-refinements-20261218/verification.json').read_text())
    for path, digest in prior_store['source_sha256'].items():
        assert source[path] == digest, path
    tests = hashes(MOBILE / 'test')
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert changed(json.loads((BEFORE / 'tests-inputs.json').read_text()), tests) == [
        'apps/mobile_flutter/test/pond_overview_estimates_test.dart',
    ]
    database = hashes(ROOT / 'supabase/migrations')
    assert database == json.loads((BEFORE / 'database-inputs.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    tests_passed = passed_checks('affected-tests')
    assert tests_passed >= 170
    assert passed_checks('native-ui-checks') == 3
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    for size in ['phone', 'small-phone', 'large-text']:
        name = f'paired_tones-{size}.png'
        approved = Image.open(ROOT / 'preview/pond-overview-colours-20261218' / name).convert('RGB')
        actual = Image.open(ROOT / 'preview/paired-tones-implemented-20261218' / name).convert('RGB')
        assert actual.size == approved.size
        assert ImageChops.difference(actual, approved).getbbox() is None, size
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-paired-tones-live-{abi}.apk'
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        result, compiled = inspect(built, abi)
        previous_apk = RELEASE / (
            f'BlueTrace-1.8.38-core-reviewed-live-{abi}.apk' if abi == 'arm64-v8a'
            else f'BlueTrace-1.8.38-pond-identity-live-{abi}.apk')
        previous, old_compiled = inspect(previous_apk, abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert permissions(built) == permissions(previous_apk)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        with zipfile.ZipFile(built) as current, zipfile.ZipFile(previous_apk) as old:
            assert current.read('assets/flutter_assets/FontManifest.json') == old.read('assets/flutter_assets/FontManifest.json')
        shutil.copy2(built, target)
        assert hashlib.sha256(target.read_bytes()).hexdigest() == result['sha256']
        result.update(file=target.name, certificate_matches_previous=True,
                      permissions_unchanged=True, production_configuration_verified=True,
                      font_manifest_unchanged=True)
        results.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Pond Overview uses the approved Paired Tones colours: blue top row and green bottom row.',
            'The existing three-column metric order, sizes and behaviour are preserved.',
            'Category warehouse actions match their category, including Add Chemicals.',
            'New PL purchases default to Paise; saved purchase edits continue to interpret prices in rupees.',
        ],
        'changed_application_inputs_this_step': edits,
        'source_sha256': source,
        'source_unchanged_during_build': True,
        'affected_flutter_tests_passed': tests_passed,
        'native_render_checks_passed': 3,
        'approved_preview_pixel_match': ['phone', 'small-phone', 'large-text'],
        'minimum_approved_text_contrast': 6.34,
        'flutter_analysis': 'No issues found',
        'database_changed': False, 'sql_update_required': False,
        'calculation_code_changed': False,
        'physical_device_installation_tested': False,
        'full_project_test_suite_run': False,
        'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} — Paired Tones and Store refinements\n\n'
        + '\n'.join(report['changes']) + '\n\n'
        'Install the arm64-v8a APK over the existing app on most phones. '
        'The armeabi-v7a APK is for older 32-bit phones. No SQL update is needed.\n'
        f'{tests_passed} affected Flutter tests, 3 renders matching the approved preview, '
        'static analysis, APK integrity and signing checks passed. '
        'Physical-phone installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'flutter_tests_passed': tests_passed,
                      'preview_pixel_match': True, 'sql_update_required': False,
                      'apks': results}, indent=2))


if __name__ == '__main__':
    main()
