"""Verify optional Create Pond location and the signed Android updates."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import subprocess

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect, source_hashes

VERSION, BUILD = '1.8.23', 332
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.23-before-create-pond-location'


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
        'apps/mobile_flutter/lib/core/data/quick_input_repository.dart',
        'apps/mobile_flutter/lib/features/farmer/add_pond_screen.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', tests)
    assert match and '[E]' not in tests, 'Affected tests failed'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database_checks = [
        'current database migrations apply locally.',
        'create_pond_optional_location_smoke',
        'manual_pond_measurements_smoke',
        'pond_boundary_location_smoke',
        'pond_location_pin_smoke',
    ]
    database = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert database.splitlines() == [f'PASS {check}' for check in database_checks]
    migration = ROOT / 'supabase/migrations/202612150002_create_pond_optional_location.sql'
    update = RELEASE / f'{STEM}-create-pond-location-update.sql'
    assert migration.read_bytes() == update.read_bytes()
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-create-pond-location-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.22-pond-preparation-actions-live-{abi}.apk'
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
            'pond-location-text', 'Location (optional)', 'create_pond_with_location_text',
            'Location must be 160 characters or fewer.', 'edit_pond_details',
            'pond-overview-start-cycle', 'home-harvest-banner',
        ):
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True,
                        requested_implementation_markers_present=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Optional written Location field in Create Pond, saved atomically with the pond and existing map boundary.',
        'validation': [
            'Empty and whitespace locations accepted',
            'Trimmed location persists and reopens in Edit Pond',
            'Unfinished location draft restored and 160-character limit enforced',
            'Existing map/pin/measurement/expense creation behavior retained',
            'Safe retries and missing-migration handling',
            'Backend owner authorization and atomic rollback',
        ],
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'affected_checks_passed': int(match[1]), 'flutter_analysis': 'No issues found',
        'database_checks': database_checks,
        'database_validation': 'Disposable isolated local Postgres; all current migrations and four smoke suites passed.',
        'legacy_sql_check_limitation': 'pond_initial_costs_smoke passed its creation and financial assertions, then failed at its historical feed fixture because current migrations require a farm Store product. This unrelated feed path was not changed.',
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'database_update_required_for_nonblank_location': True,
        'visual_evidence': 'preview/create-pond-optional-location-20261215',
        'full_suite_repeated': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks) +
        f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Optional Create Pond Location\n\n'
        'Create Pond includes Location (optional), matching Edit Pond.\n'
        'Empty location is allowed. Entered text is trimmed and saved with the pond.\n'
        'Map boundary, entered size/depth and accounting behavior are retained.\n'
        'Location is included in unfinished session drafts and limited to 160 characters.\n\n'
        f'Run {update.name} once in the Supabase SQL Editor before using a filled Location field.\n'
        'This adds the atomic creation endpoint and preserves existing creation calls and permissions.\n'
        'The live database has not been modified by this local build.\n\n'
        f'{int(match[1])} affected Flutter checks passed; static analysis found no issues.\n'
        'Current migrations and four database smoke suites passed in isolated local Postgres.\n'
        'Package, higher version codes, existing signing certificate, APK integrity and live configuration verified.\n'
        'Physical-device installation was not tested. The full project test suite was not repeated.\n'
        'Install the appropriate APK over the existing app to retain its local records.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(match[1]),
                      'database_update': update.name, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
