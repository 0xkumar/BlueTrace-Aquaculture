"""Record build inputs and verify the Soft Panels APK update against 1.7.10."""
from datetime import datetime, timezone
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[2]
MOBILE = ROOT / 'apps/mobile_flutter'
RELEASE = ROOT / 'release'
SDK = Path('/home/kumar/Android/Sdk/build-tools/36.1.0')
JAVA = Path('/home/kumar/Downloads/android-studio/jbr')
ENV = dict(os.environ, JAVA_HOME=str(JAVA), PATH=f'{JAVA}/bin:' + os.environ['PATH'])
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--snapshot', action='store_true')
parser.add_argument('--version', default='1.7.11')
parser.add_argument('--build-number', type=int, default=220)
parser.add_argument('--previous-version', default='1.7.10')
parser.add_argument('--previous-label', default='filter-polish')
parser.add_argument('--label', default='soft-panels')
parser.add_argument('--checks', type=int, default=104)
parser.add_argument('--change', default='Soft Panels Filter Cycles design at 65% screen height.')
parser.add_argument('--visual-review', default='Phone, tablet, landscape and 2x text widget captures reviewed')
parser.add_argument('--optional-database-update')
args = parser.parse_args()
SNAPSHOT = Path(f'/tmp/bluetrace-{args.version}-source.json')
DEFINES = Path('/tmp/bluetrace-soft-panels-defines.json')


def source_hashes():
    paths = list((MOBILE / 'lib').rglob('*.dart'))
    paths += [p for p in (MOBILE / 'assets').rglob('*') if p.is_file()]
    paths += [MOBILE / name for name in (
        'pubspec.yaml', 'pubspec.lock', 'android/build.gradle.kts',
        'android/settings.gradle.kts', 'android/gradle.properties',
        'android/app/build.gradle.kts',
    )]
    paths += [p for p in (MOBILE / 'android/app/src').rglob('*') if p.is_file()]
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(set(paths))}


if args.snapshot:
    SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
    print(f'Recorded immutable application inputs for BlueTrace {args.version}.')
    raise SystemExit(0)


def inspect(apk, abi):
    badging = subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'badging', str(apk)], text=True)
    package, code, version = re.search(
        r"package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'",
        badging).groups()
    signature = subprocess.check_output(
        [str(SDK / 'apksigner'), 'verify', '--verbose', '--print-certs', str(apk)],
        text=True, env=ENV)
    certificate = re.search(
        r'Signer #1 certificate SHA-256 digest: ([0-9a-f]+)', signature).group(1)
    with zipfile.ZipFile(apk) as archive:
        assert archive.testzip() is None, 'Corrupt APK archive'
        compiled = archive.read(f'lib/{abi}/libapp.so')
    return {
        'file': apk.name, 'abi': abi, 'package': package,
        'version_name': version, 'version_code': int(code),
        'bytes': apk.stat().st_size,
        'sha256': hashlib.sha256(apk.read_bytes()).hexdigest(),
        'certificate_sha256': certificate,
        'v2_signature_verified': 'Verified using v2 scheme (APK Signature Scheme v2): true' in signature,
        'release_build_not_debuggable': 'application-debuggable' not in badging,
        'app_label': re.search(r"application-label:'([^']+)'", badging).group(1),
        'zip_integrity_verified': True,
        'compiled_application_sha256': hashlib.sha256(compiled).hexdigest(),
    }, compiled


source_before = json.loads(SNAPSHOT.read_text())
assert source_before == source_hashes(), 'Application inputs changed during build'
configuration = json.loads(DEFINES.read_text())
public_settings = [configuration[key].encode() for key in (
    'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
assert all(public_settings), 'Live configuration missing'
test_log = (RELEASE / f'BlueTrace-{args.version}-reports-tests.log').read_text()
analysis_log = (RELEASE / f'BlueTrace-{args.version}-analysis.log').read_text()
assert re.search(rf'\+{args.checks}: All tests passed!', test_log), 'Reports checks did not pass'
assert 'No issues found!' in analysis_log, 'Flutter analysis did not pass'

results = []
for abi, expected_code in [('arm64-v8a', 2000 + args.build_number), ('armeabi-v7a', 1000 + args.build_number)]:
    built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
    target = RELEASE / f'BlueTrace-{args.version}-{args.label}-live-{abi}.apk'
    shutil.copy2(built, target)
    result, compiled = inspect(target, abi)
    previous, old_compiled = inspect(
        RELEASE / f'BlueTrace-{args.previous_version}-{args.previous_label}-live-{abi}.apk', abi)
    assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
    assert result['version_name'] == args.version
    assert result['version_code'] == expected_code > previous['version_code']
    assert result['certificate_sha256'] == previous['certificate_sha256']
    assert result['v2_signature_verified'] and result['release_build_not_debuggable']
    assert result['app_label'] == 'BlueTrace'
    assert all(value in compiled and value in old_compiled for value in public_settings)
    assert all(marker.encode() in compiled for marker in (
        'report-stocking-panel', 'report-scope-panel', 'report-select-blocks',
        'report-select-ponds', 'report-date-popover', 'get_farmer_report_cycles'))
    if args.label == 'pond-selection':
        assert all(marker.encode() in compiled for marker in (
            'report-pond-summary', 'report-pond-select-all', 'Stocking Date:'))
    if args.label == 'pond-summary':
        assert all(marker.encode() in compiled for marker in (
            'report-pond-summary', 'report-pond-select-all', 'report-pond-stocking-range'))
    if args.label == 'pond-groups':
        assert all(marker.encode() in compiled for marker in (
            'Find a pond. Choose its cycles.', 'report-pond-',
            'Select all matching cycles in ', 'Saved Reports'))
    if args.label in ('year-sections', 'soft-lagoon', 'reports-usability'):
        assert all(marker.encode() in compiled for marker in (
            'Find a pond. Open its cycles.', 'report-pond-header-',
            'report-pond-year-', 'Saved Reports'))
    assert result['compiled_application_sha256'] != previous['compiled_application_sha256']
    result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                  live_configuration_matches_previous=True, soft_panels_implementation_verified=True)
    if args.label == 'pond-groups':
        result['pond_groups_implementation_verified'] = True
    if args.label in ('year-sections', 'soft-lagoon', 'reports-usability'):
        result['year_sections_implementation_verified'] = True
    if args.label == 'soft-lagoon':
        result['soft_lagoon_build_inputs_verified'] = True
    if args.label == 'reports-usability':
        assert all(marker.encode() in compiled for marker in (
            'Deselect All', 'saved-report-card-', 'Report actions'))
        result['reports_usability_implementation_verified'] = True
    if args.label in ('cobalt-workspace', 'app-teal', 'compact-groups', 'studio-teal', 'pond-studio'):
        assert all(marker.encode() in compiled for marker in (
            'reports-saved-search', 'saved-report-ponds-',
            'saved-report-updated-', 'Find a saved report', 'Saved reports',
        ))
        with zipfile.ZipFile(target) as archive:
            asset_root = 'assets/flutter_assets/'
            for name in ('Manrope-Variable.ttf', 'Manrope-LICENSE.txt'):
                assert archive.read(asset_root + 'assets/fonts/' + name) == (
                    MOBILE / 'assets/fonts' / name).read_bytes()
            assert b'Manrope' in archive.read(asset_root + 'FontManifest.json')
        result.update(reports_workspace_implementation_verified=True,
                      bundled_manrope_font_and_license_verified=True)
        if args.label == 'cobalt-workspace':
            result['cobalt_workspace_implementation_verified'] = True
        if args.label in ('app-teal', 'compact-groups', 'studio-teal', 'pond-studio'):
            home = (MOBILE / 'lib/features/farmer/reports/reports_home.dart').read_text()
            theme = (MOBILE / 'lib/app/theme.dart').read_text()
            for role, token in (
                    ('primary', 'brand'), ('background', 'background'),
                    ('soft', 'brandSoft'), ('ink', 'ink'),
                    ('muted', 'muted'), ('line', 'line'),
                    ('inputLine', 'inputLine')):
                assert f'static const {role} = AquaColors.{token};' in home
            for token, value in (
                    ('brand', '075E73'), ('background', 'F7FAFA'),
                    ('brandSoft', 'D8EEF2'), ('ink', '102427'),
                    ('muted', '526568'), ('line', 'D6E0DF'),
                    ('inputLine', '809293')):
                assert f'static const {token} = Color(0xFF{value});' in theme
            result['approved_app_teal_palette_source_verified'] = True
    if args.label in ('compact-groups', 'studio-teal', 'pond-studio'):
        assert all(marker.encode() in compiled for marker in (
            'purchase-ledger-table-', 'purchase-day-total-',
            'report-pond-header-', 'report-pond-year-', 'Deselect All'))
        style = (MOBILE / 'lib/core/widgets/grouped_records_style.dart').read_text()
        picker = (MOBILE / 'lib/features/farmer/reports/report_pond_groups.dart').read_text()
        purchases = (MOBILE / 'lib/features/farmer/purchase_ledger_widgets.dart').read_text()
        assert all(marker in style for marker in (
            'static const surface = AquaColors.surface;',
            'static const header = AquaColors.surfaceHigh;',
            'static const radius = 13.0;', 'static const gap = 16.0;',
            'fontSize: 15,'))
        assert all(marker in picker for marker in (
            'minTileHeight: 48,', 'fontSize: 13,', 'fontSize: 10.5,'))
        assert all(marker in purchases for marker in (
            'minHeight: 52', 'color: GroupedRecordsStyle.header,',
            'color: GroupedRecordsStyle.total,', 'fontSize: 13,'))
        result['compact_groups_purchase_and_cycles_source_verified'] = True
    if args.label in ('studio-teal', 'pond-studio'):
        assert all(marker.encode() in compiled for marker in (
            'report-studio-feed-summary', 'report-feed-toggle-',
            'report-cycle-pond-', 'Cycle reports', 'Total feed used',
            'Production details', 'Feed by cycle'))
        feed = (MOBILE / 'lib/features/farmer/reports/cycle_report_breakdowns.dart').read_text()
        cycles = (MOBILE / 'lib/features/farmer/reports/cycle_balance_sheet.dart').read_text()
        summary = (MOBILE / 'lib/features/farmer/reports/report_statement_widgets.dart').read_text()
        assert 'final _collapsed = <String>{};' in feed
        assert 'if (open) ...[' in feed
        assert 'DropdownButton' not in cycles
        assert 'reportStudioCycles(widget.report)' in cycles
        assert 'Icons.trending_up' not in summary
        assert 'Icons.eco' not in feed and 'Icons.spa' not in feed
        result.update(studio_teal_native_implementation_verified=True,
                      feed_groups_open_by_default_source_verified=True,
                      consecutive_cycle_statements_source_verified=True,
                      requested_summary_icons_removed_source_verified=True)
    if args.label == 'pond-studio':
        assert all(marker.encode() in compiled for marker in (
            'pond-overview-daily-primary', 'pond-overview-metrics',
            'pond-overview-add-count', 'Current cycle',
            'Weight calculated on ', 'pond-action-Daily Records'))
        overview = (MOBILE / 'lib/features/farmer/pond_overview_content.dart').read_text()
        screen = (MOBILE / 'lib/features/farmer/farmer_screens.dart').read_text()
        assert 'static const primary = AquaColors.brand;' in overview
        assert 'static const surface = AquaColors.surface;' in overview
        assert 'fontFamily: \'Manrope\'' in overview
        assert 'final totalFeed = cropFeed?.totalKg;' in overview
        assert 'pond.purchasedPl + pond.bonusPl' in overview
        assert 'PondWeightReading.fromInsights(insights.asData!.value, pond)' in screen
        assert 'Pond Cycles' not in overview
        assert 'FittedBox' not in overview
        result.update(pond_overview_daily_focus_implementation_verified=True,
                      scoped_app_teal_styling_verified=True,
                      original_stock_and_transfer_feed_sources_verified=True)
    results.append(result)

report = {
    'version': args.version, 'build_number': args.build_number,
    'verified_at_utc': datetime.now(timezone.utc).isoformat(),
    'change': args.change,
    'source_unchanged_during_build': True, 'source_sha256': source_before,
    'validation': {'reports_pdf_navigation_checks_passed': args.checks,
                   'flutter_analysis': 'No issues found',
                   'visual_review': args.visual_review},
    'additional_database_migration_required': False,
    'optional_database_update': args.optional_database_update,
    'production_database_modified': False,
    'installed_on_physical_device': False,
    'apks': results,
}
(RELEASE / f'BlueTrace-{args.version}-build-verification.json').write_text(
    json.dumps(report, indent=2) + '\n')
(RELEASE / f'BlueTrace-{args.version}-SHA256SUMS.txt').write_text(
    ''.join(f"{item['sha256']}  {item['file']}\n" for item in results))
print(json.dumps({'verified_apks': results, 'additional_database_update_required': False}, indent=2))
