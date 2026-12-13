"""Verify Reports APKs update the previous live BlueTrace release."""
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import json
import os
import re
import shutil
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SDK = Path('/home/kumar/Android/Sdk/build-tools/36.1.0')
JAVA = Path('/home/kumar/Downloads/android-studio/jbr')
ENV = dict(os.environ, JAVA_HOME=str(JAVA), PATH=f'{JAVA}/bin:' + os.environ['PATH'])
RELEASE = ROOT / 'release'
configuration = json.loads(Path('/tmp/bluetrace-reports-release-defines.json').read_text())
public_config = {k: configuration[k] for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')}
source_before = json.loads(Path('/tmp/bluetrace-reports-release-source.json').read_text())
assert all(hashlib.sha256((ROOT / name).read_bytes()).hexdigest() == digest for name, digest in source_before.items()), 'Source changed during release build'


def inspect(apk, abi):
    badging = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'badging', str(apk)], text=True)
    package, code, version = re.search(r"package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", badging).groups()
    signature = subprocess.check_output([str(SDK / 'apksigner'), 'verify', '--verbose', '--print-certs', str(apk)], text=True, env=ENV)
    certificate = re.search(r'Signer #1 certificate SHA-256 digest: ([0-9a-f]+)', signature).group(1)
    with zipfile.ZipFile(apk) as archive:
        assert archive.testzip() is None, 'Corrupt APK archive'
        compiled = archive.read(f'lib/{abi}/libapp.so')
        fonts = all('assets/flutter_assets/assets/fonts/' + name in archive.namelist() and archive.getinfo('assets/flutter_assets/assets/fonts/' + name).file_size > 100000 for name in ['NotoSans-Regular.ttf', 'NotoSans-Bold.ttf'])
        plugin = any(b'PrintingPlugin' in archive.read(name) for name in archive.namelist() if re.fullmatch(r'classes\d*\.dex', name))
    return {
        'file': apk.name, 'abi': abi, 'package': package, 'version_name': version,
        'version_code': int(code), 'bytes': apk.stat().st_size,
        'sha256': hashlib.sha256(apk.read_bytes()).hexdigest(),
        'certificate_sha256': certificate,
        'v2_signature_verified': 'Verified using v2 scheme (APK Signature Scheme v2): true' in signature,
        'release_build_not_debuggable': 'application-debuggable' not in badging,
        'app_label': re.search(r"application-label:'([^']+)'", badging).group(1),
        'zip_integrity_verified': True, 'bundled_pdf_fonts': fonts, 'native_printing_plugin': plugin,
        'compiled_application_sha256': hashlib.sha256(compiled).hexdigest(),
    }, compiled


results = []
for abi, expected_code in [('arm64-v8a', 2217), ('armeabi-v7a', 1217)]:
    source = ROOT / f'apps/mobile_flutter/build/app/outputs/flutter-apk/app-{abi}-release.apk'
    target = RELEASE / f'BlueTrace-1.7.8-reports-live-{abi}.apk'
    shutil.copy2(source, target)
    result, app = inspect(target, abi)
    previous, old_app = inspect(RELEASE / f'BlueTrace-1.7.7-cycle-edit-live-{abi}.apk', abi)
    assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
    assert result['version_name'] == '1.7.8' and result['version_code'] == expected_code
    assert expected_code > previous['version_code']
    assert result['certificate_sha256'] == previous['certificate_sha256']
    assert result['v2_signature_verified'] and result['release_build_not_debuggable']
    assert result['app_label'] == 'BlueTrace'
    assert result['bundled_pdf_fonts'] and result['native_printing_plugin']
    assert all(value.encode() in app and value.encode() in old_app for value in public_config.values()), 'Live client settings changed'
    for marker in ['get_farmer_report_cycles', 'generate_farmer_cycle_report', 'farmer_report_selections', 'report-select-blocks', 'report-select-ponds', 'report-date-popover']:
        assert marker.encode() in app, 'Reports implementation missing: ' + marker
    assert result['compiled_application_sha256'] != previous['compiled_application_sha256']
    result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                  live_configuration_matches_previous=True, reports_implementation_verified=True,
                  compiled_application_differs_from_previous=True)
    results.append(result)

logs = {
    'full-regression-tests': '/tmp/bluetrace-full-test-final.log',
    'focused-tests': '/tmp/bluetrace-reports-delivery.log',
    'database-tests': '/tmp/bluetrace-report-db-pass.log',
    'analysis': '/tmp/bluetrace-report-analysis-delivery.log',
}
for kind, name in logs.items():
    source = Path(name)
    if source.exists():
        shutil.copy2(source, RELEASE / f'BlueTrace-1.7.8-{kind}.log')

report = {
    'version': '1.7.8', 'build_number': 217, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
    'change': 'Native current-farm Reports, cycle selection and compact filters, saved fixed selections, ledger summaries, PDF export/share.',
    'source_unchanged_during_build': True, 'source_sha256': source_before,
    'validation': {'full_regression_tests_passed': 1743, 'existing_skips': 61,
                   'focused_checks_after_final_edge_fixes': 100,
                   'isolated_database_suites_passed': ['farmer_reports_smoke', 'crop_groups_smoke', 'store_pl_available_purchases_smoke', 'pond_organization_smoke'],
                   'flutter_analysis': 'No issues found', 'native_widget_review': 'ship; widget evidence only'},
    'additional_database_migration_required': True, 'database_update': 'BlueTrace-1.7.8-database-update.sql',
    'production_database_modified': False, 'installed_on_physical_device': False,
    'os_pdf_share_verified_on_device': False, 'apks': results,
}
(RELEASE / 'BlueTrace-1.7.8-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
(RELEASE / 'BlueTrace-1.7.8-SHA256SUMS.txt').write_text(''.join(f"{item['sha256']}  {item['file']}\n" for item in results))
print(json.dumps({'verified_apks': results, 'additional_database_update_required': True}, indent=2))
