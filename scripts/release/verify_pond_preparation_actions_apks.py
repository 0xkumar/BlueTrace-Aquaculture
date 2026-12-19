"""Verify the approved Pond Overview actions and signed Android updates."""

from datetime import datetime, timezone
import json
import re
import shutil
import subprocess
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect, source_hashes

VERSION, BUILD = '1.8.22', 331
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.22-before-pond-preparation-actions'


def permissions(path):
    return sorted(line for line in subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'permissions', str(path)], text=True).splitlines()
        if line.startswith('uses-permission'))


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application changed during APK build'
    before = json.loads((ROLLBACK / 'application-inputs.json').read_text())
    changed = sorted(key for key in set(source) | set(before) if source.get(key) != before.get(key))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_overview_content.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', tests)
    assert match and '[E]' not in tests, 'Affected tests failed'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database = (RELEASE / f'{STEM}-database-tests.log').read_text()
    database_checks = [
        'current database migrations apply locally.',
        'pond_no_cycle_edit_smoke',
        'cycle_pond_edits_smoke',
        'pond_boundary_location_smoke',
        'pond_location_pin_smoke',
        'pond_preparation_smoke',
    ]
    assert database.splitlines() == [f'PASS {check}' for check in database_checks]
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-preparation-actions-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.21-harvest-subtle-live-{abi}.apk'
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
            assert configuration[key].encode() in compiled and configuration[key].encode() in old_compiled
        for marker in (
            'pond-overview-start-cycle', 'Start Cycle', 'Edit Pond',
            'get_pond_edit_context', 'edit_pond_details',
            'Best harvest price', 'Explore support', 'home-harvest-banner',
        ):
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            image = 'assets/images/harvest-support-hero.webp'
            assert archive.read(f'assets/flutter_assets/{image}') == (MOBILE / image).read_bytes()
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True,
                        requested_implementation_markers_present=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Approved second design: fixed Start Cycle footer and Edit Pond menu for ponds without a running cycle.',
        'edit_pond_validation': [
            'No-cycle edit opens, saves and refreshes the overview',
            'Cancel leaves saved details unchanged',
            'Invalid and duplicate edits rejected',
            'Pond preparation records and cost preserved',
            'Existing owner authorization retained',
        ],
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'affected_checks_passed': int(match[1]), 'flutter_analysis': 'No issues found',
        'database_checks': database_checks,
        'database_validation': 'Disposable isolated local Postgres; all current migrations and five smoke suites passed.',
        'visual_evidence': 'preview/pond-preparation-actions-implemented-20261215',
        'full_suite_repeated': False, 'new_database_migration_required': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Pond Overview preparation actions\n\n'
        'Approved second design: fixed bottom Start Cycle button for owners of ponds without a running cycle.\n'
        'These ponds show only Edit Pond in the three-dot menu. Running ponds retain their existing three options.\n'
        'Edit Pond verified: no-cycle loading, save and overview refresh, cancel, validation and duplicate handling.\n'
        'Existing preparation records survive pond edits. Existing owner authorization is retained.\n\n'
        f'{int(match[1])} affected Flutter checks passed; static analysis found no issues.\n'
        'Current migrations and five database smoke suites passed in isolated local Postgres.\n'
        'Package, higher version codes, existing signing certificate, APK integrity and live configuration verified.\n'
        'Physical-device installation was not tested. The full project test suite was not repeated.\n'
        'This UI update requires no new database migration; no live database data was modified.\n'
        'Install the appropriate APK over the existing app to retain its local records.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(match[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
