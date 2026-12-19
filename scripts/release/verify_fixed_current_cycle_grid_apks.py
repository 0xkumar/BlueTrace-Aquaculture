"""Verify the fixed three-column Current cycle layout and signed release APKs."""

from datetime import datetime, timezone
import json
import re
import shutil
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import hashes, changed, contains

VERSION, BUILD = '1.8.37', 346
STEM = f'BlueTrace-{VERSION}'
BEFORE = RELEASE / 'ui-rollback/1.8.37-before-fixed-cycle-grid'


def passed_checks(name):
    log = (RELEASE / f'{STEM}-{name}.log').read_text()
    match = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', log)
    assert match and '[E]' not in log, log[-2000:]
    return int(match[1])


def outside_grid(source):
    start = source.index('class _OverviewMetricsGrid extends StatelessWidget')
    end = source.index('class _Metric extends StatelessWidget', start)
    return (source[:start] + source[end:]).replace("import 'package:intl/intl.dart' hide TextDirection;", "import 'package:intl/intl.dart';")


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application source changed during build'
    edits = changed(json.loads((BEFORE / 'application-inputs.json').read_text()), source)
    assert edits == sorted('apps/mobile_flutter/' + p for p in [
        'lib/features/farmer/pond_overview_content.dart', 'pubspec.yaml',
    ]), edits
    tests = hashes(MOBILE / 'test')
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    test_edits = changed(json.loads((BEFORE / 'tests-inputs.json').read_text()), tests)
    assert test_edits == sorted(['apps/mobile_flutter/test/pond_overview_estimates_test.dart', 'apps/mobile_flutter/test/pond_overview_screen_test.dart']), test_edits
    database = hashes(ROOT / 'supabase/migrations')
    assert database == json.loads((BEFORE / 'database-inputs.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    overview_path = 'apps/mobile_flutter/lib/features/farmer/pond_overview_content.dart'
    assert outside_grid((ROOT / overview_path).read_text()) == outside_grid((BEFORE / overview_path).read_text())
    grid = (ROOT / overview_path).read_text()
    assert 'if (stack)' not in grid
    assert 'row(0), const SizedBox(height: 8), row(3)' in grid
    tests_passed = passed_checks('affected-tests')
    native_passed = passed_checks('native-ui-checks')
    assert tests_passed == 158 and native_passed == 7
    rpc_passed = passed_checks('cycle-rpc-check')
    assert rpc_passed == 1
    assert 'PASS: Current schema starts and retries Pond Number 6' in (RELEASE / f'{STEM}-cycle-diagnostic-local.log').read_text()
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    evidence = ROOT / 'preview/fixed-current-cycle-grid-20261217'
    for name in ['DOC0-phone', 'DOC0-small-phone', 'DOC0-large-text', 'DOC1-phone',
                 'long-values-phone', 'long-values-small-phone', 'existing-pond']:
        assert (evidence / f'{name}-full.png').is_file()
        assert json.loads((evidence / f'{name}.json').read_text())['columns'] == 3
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-fixed-cycle-grid-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        old_apk = RELEASE / f'BlueTrace-1.8.36-moon-larger-event-live-{abi}.apk'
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
        for marker in ['Current cycle', 'Total Feed', 'Today Feed', 'Est FCR', 'Est Biomass',
                       'Shrimp Count', 'Est Survival', '_OverviewMetricsGrid', 'pond-overview-']:
            assert contains(compiled, marker), marker
        with zipfile.ZipFile(target) as current, zipfile.ZipFile(old_apk) as old:
            assert current.read('assets/flutter_assets/FontManifest.json') == old.read(
                'assets/flutter_assets/FontManifest.json')
            assert current.read('assets/flutter_assets/assets/fonts/NotoSansTelugu-Bold.ttf') == (
                MOBILE / 'assets/fonts/NotoSansTelugu-Bold.ttf').read_bytes()
        result.update(certificate_matches_previous=True, permissions_unchanged=True,
                      production_configuration_matches_previous=True,
                      compiled_implementation_markers_present=True,
                      font_manifest_unchanged=True, telugu_font_matches_source=True)
        results.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Current cycle keeps two rows of three outlined tiles for every pond and value.',
            'Long values move units/support to a second line; only oversized numbers scale inside their own tile.',
            'No quantities are abbreviated or truncated. Shared text slots keep the six tiles aligned.',
            'Pond calculations, other screens and live backend records are unchanged.',
        ],
        'cycle_error_diagnosis': 'User-provided live read-only result shows two Pond Number 6 records in Kumar Farms, one closed and a different one active. Reopening the closed row conflicts with the other active name. No backend repair applied.',
        'local_preparation_cycle_check_passed': True,
        'test_timezone': 'Asia/Kolkata',
        'changed_application_inputs': edits, 'changed_test_inputs': test_edits,
        'source_sha256': source, 'source_unchanged_during_build': True,
        'focused_tests_passed': tests_passed, 'native_ui_checks_passed': native_passed,
        'cycle_rpc_checks_passed': rpc_passed,
        'total_checks_passed': tests_passed + native_passed + rpc_passed,
        'flutter_analysis': 'No issues found',
        'database_migrations_unchanged': True, 'new_database_migration_required': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'full_project_test_suite_run': False,
        'visual_evidence': str(evidence.relative_to(ROOT)), 'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Fixed Current cycle layout\n\n'
        + '\n'.join(report['changes']) + '\n\n'
        'Install arm64-v8a over the current app on most phones; use armeabi-v7a for an older 32-bit phone. '
        'Package and signing identity match the preceding version. No SQL update is needed.\n'
        f'{tests_passed} focused tests and {native_passed} native screen checks passed; analysis is clean. '
        'Checks cover DOC 0 and DOC 1 counts, long populations/feed values, 320px layouts, 2x text, '
        'existing ponds, preparation screens and Start Cycle. One RPC check proves an existing pond is reused.\n'
        'APK signatures, versions, archive integrity, permissions, production configuration, fonts and source hashes verified. '
        'Physical-device installation and the full project test suite were not run.\n'
    )
    print(json.dumps({'version': VERSION, 'checks_passed': report['total_checks_passed'],
                      'new_sql_required': False, 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
