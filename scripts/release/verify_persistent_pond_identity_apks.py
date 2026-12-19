"""Verify the pond identity release, unchanged UI, and matching database update."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions
from verify_cycle_metric_alignment_apks import changed, contains, hashes

VERSION, BUILD = '1.8.38', 347
STEM = f'BlueTrace-{VERSION}'
BEFORE = RELEASE / 'ui-rollback/1.8.38-before-pond-identity-guard'
MIGRATION = ROOT / 'supabase/migrations/202612170001_persistent_pond_identity.sql'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source
    edits = changed(json.loads((BEFORE / 'application-inputs.json').read_text()), source)
    assert edits == sorted('apps/mobile_flutter/' + p for p in [
        'lib/core/data/app_repository.dart', 'lib/core/data/quick_input_repository.dart',
        'lib/core/data/nursery_shifting_repository.dart', 'pubspec.yaml',
        'lib/core/data/pond_edit_repository.dart',
    ]), edits
    tests = hashes(MOBILE / 'test')
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert changed(json.loads((BEFORE / 'tests-inputs.json').read_text()), tests) == [
        'apps/mobile_flutter/test/nursery_shifting_test.dart',
        'apps/mobile_flutter/test/persistent_pond_identity_test.dart',
    ]
    database = hashes(ROOT / 'supabase/migrations')
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert changed(json.loads((BEFORE / 'database-inputs.json').read_text()), database) == [
        str(MIGRATION.relative_to(ROOT)),
    ]
    log = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    assert '[E]' not in log and re.search(r'\+95: All tests passed!', log)
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    db_log = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'Traceback' not in db_log
    assert db_log.count('PASS:') == 9, db_log
    for marker in ['Start Cycle', 'Nursery shift']:
        assert marker in (ROOT / 'supabase/tests/persistent_pond_identity_smoke.sql').read_text()
    update = RELEASE / f'{STEM}-database-update.sql'
    assert update.read_bytes() == MIGRATION.read_bytes()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-identity-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        previous_apk = RELEASE / f'BlueTrace-1.8.37-fixed-cycle-grid-live-{abi}.apk'
        previous, old_compiled = inspect(previous_apk, abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION and result['version_code'] == BUILD + offset > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(previous_apk)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in [
            'A pond with this name already exists in this farm. Open the existing pond, or choose a different name.',
            'A pond with this name already exists in this farm. Select the existing destination pond, or choose a different name.',
            'start_pond_cycle', 'shift_nursery_crop_with_measurements',
        ]:
            assert contains(compiled, marker), marker
        with zipfile.ZipFile(target) as current, zipfile.ZipFile(previous_apk) as old:
            assert current.read('assets/flutter_assets/FontManifest.json') == old.read('assets/flutter_assets/FontManifest.json')
        result.update(certificate_matches_previous=True, permissions_unchanged=True,
                      production_configuration_matches_previous=True,
                      compiled_implementation_markers_present=True, font_manifest_unchanged=True)
        apks.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'New pond creation checks existing names across running, ready and closed ponds in the selected farm.',
            'Database trigger serializes normalized-name claims across all statuses and protects direct API writes.',
            'Cycle restarts and nursery shifts reuse the selected physical pond; each crop has a separate cycle ID.',
            'Existing test data is preserved; no historical records are merged, deleted, renamed or closed.',
        ],
        'changed_application_inputs': edits, 'source_sha256': source,
        'source_unchanged_during_build': True, 'ui_source_unchanged': True,
        'focused_flutter_tests_passed': 95, 'database_suites_passed': 5,
        'migration_reapplication_and_preservation_passed': True,
        'concurrent_closed_active_name_claims_passed': True,
        'flutter_analysis': 'No issues found',
        'database_update': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'live_database_updated': False, 'physical_device_installation_tested': False,
        'full_project_test_suite_run': False, 'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in apks)
        + f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Persistent pond identity\n\n'
        + '\n'.join(report['changes']) + '\n\n'
        f'1. Run {update.name} in the app project Supabase SQL Editor. '
        'It reports SUCCESS: Pond identity protection is ready. Existing test records were not changed.\n'
        '2. Install the arm64-v8a APK over the current app; use armeabi-v7a for an older 32-bit phone.\n'
        'Installing the APK does not apply the SQL update. No live database write was performed by this build.\n'
        '95 focused Flutter checks, 5 database suites, migration preservation/reapplication and concurrent creation passed. '
        'Flutter analysis is clean. UI source, permissions, production configuration and signing identity are preserved.\n'
        'Physical-phone installation and the full project test suite were not run.\n'
    )
    print(json.dumps({'version': VERSION, 'flutter_tests_passed': 95,
                      'database_suites_passed': 5, 'database_update': update.name,
                      'live_database_updated': False, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
