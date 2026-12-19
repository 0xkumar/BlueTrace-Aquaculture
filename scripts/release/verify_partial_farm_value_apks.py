"""Verify partial farm valuation, coverage labels and signed update APKs."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import changed, contains, hashes

VERSION, BUILD = '1.8.40', 349
STEM = f'BlueTrace-{VERSION}'
BEFORE = RELEASE / 'ui-rollback/1.8.40-before-partial-farm-value'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Source changed during build'
    edits = changed(json.loads((BEFORE / 'application-inputs.json').read_text()), source)
    assert edits == [
        'apps/mobile_flutter/lib/core/domain/farm_overview.dart',
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], edits
    tests = hashes(MOBILE / 'test')
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert changed(json.loads((BEFORE / 'tests-inputs.json').read_text()), tests) == [
        'apps/mobile_flutter/test/compact_farmer_home_test.dart',
        'apps/mobile_flutter/test/running_farm_overview_test.dart',
    ]
    database = hashes(ROOT / 'supabase/migrations')
    assert database == json.loads((BEFORE / 'database-inputs.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    log = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+): All tests passed!', log)
    assert passed and '[E]' not in log, log[-2000:]
    assert int(passed[1]) == 85
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    before_tests = (RELEASE / f'{STEM}-regression-before.log').read_text()
    assert '+1 -3: Some tests failed.' in before_tests
    for name in ['partial-390-scale-1.0', 'partial-320-scale-1.0', 'partial-320-scale-1.5']:
        assert (ROOT / 'preview/partial-farm-value-implemented-20261218' / f'{name}.png').is_file()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'{STEM}-partial-farm-value-live-{abi}.apk'
        result, compiled = inspect(built, abi)
        previous_apk = RELEASE / f'BlueTrace-1.8.39-paired-tones-live-{abi}.apk'
        previous, old_compiled = inspect(previous_apk, abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert permissions(built) == permissions(previous_apk)
        assert compiled != old_compiled
        assert contains(compiled, 'farm-value-coverage')
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        with zipfile.ZipFile(built) as current, zipfile.ZipFile(previous_apk) as old:
            assert current.read('assets/flutter_assets/FontManifest.json') == old.read('assets/flutter_assets/FontManifest.json')
        shutil.copy2(built, target)
        assert hashlib.sha256(target.read_bytes()).hexdigest() == result['sha256']
        result.update(file=target.name, certificate_matches_previous=True,
                      permissions_unchanged=True, production_configuration_verified=True,
                      font_manifest_unchanged=True, coverage_implementation_marker_present=True)
        results.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Farm Overview totals ponds with usable valuations even when another running pond lacks a count, biomass, price or financial access.',
            'A visible coverage line identifies partial totals, for example 1 of 2 running ponds valued.',
            'Unknown valuations remain unavailable when no pond can be valued; genuine zero values remain distinguishable.',
            'Exact currency rounding, overflow protection, price eligibility and other farm metrics are preserved.',
        ],
        'changed_application_inputs': edits, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'affected_flutter_tests_passed': int(passed[1]),
        'regressions_reproduced_before_fix': 3,
        'partial_value_render_sizes': ['390px', '320px', '320px at 1.5x text'],
        'flutter_analysis': 'No issues found',
        'database_changed': False, 'sql_update_required': False,
        'physical_device_installation_tested': False,
        'full_project_test_suite_run': False, 'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} — Partial farm value\n\n'
        + '\n'.join(report['changes']) + '\n\n'
        'Install the arm64-v8a APK over the existing app on most phones. '
        'Use armeabi-v7a for older 32-bit phones. No SQL update is needed.\n'
        '85 focused checks, static analysis, APK integrity and signing verification passed. '
        'Physical-phone installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'tests_passed': int(passed[1]),
                      'sql_update_required': False, 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
