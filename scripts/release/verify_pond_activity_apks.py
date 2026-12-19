"""Verify the signed Pond Activity APKs, scoped source changes and required SQL."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions

VERSION, BUILD = '1.8.29', 338
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application source changed during APK build'
    before = json.loads((RELEASE / 'ui-rollback/1.8.29-before-pond-activity/application-inputs.json').read_text())
    changed = sorted(k for k in set(source) | set(before) if source.get(k) != before.get(k))
    expected = sorted('apps/mobile_flutter/' + p for p in [
        'lib/core/data/pond_activity_repository.dart', 'lib/core/domain/pond_activity.dart',
        'lib/features/farmer/farmer_screens.dart', 'lib/features/farmer/pond_activity_screen.dart',
        'lib/features/farmer/pond_activity_details_sheet.dart',
        'lib/features/farmer/pond_overview_content.dart', 'pubspec.yaml',
    ])
    assert changed == expected, changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', tests)
    assert passed and '[E]' not in tests
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database = (RELEASE / f'{STEM}-database-tests.log').read_text()
    checks = ['current database migrations apply locally.', 'pond_activity_smoke',
              'pond_insights_financial_details_smoke', 'nursery_calculation_consistency_smoke',
              'pond_preparation_smoke', 'create_pond_optional_location_smoke',
              'Pond Activity migration can be applied again without importing legacy logs.']
    assert all(f'PASS {check}' in database for check in checks), database[-1500:]
    migration = ROOT / 'supabase/migrations/202612150004_pond_activity.sql'
    update = RELEASE / f'{STEM}-pond-activity-update.sql'
    assert migration.read_bytes() == update.read_bytes()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-activity-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.28-insights-financials-live-{abi}.apk'
        prior, prior_compiled = inspect(prior_path, abi)
        assert result['package'] == prior['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > prior['version_code']
        assert result['certificate_sha256'] == prior['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(prior_path)
        assert compiled != prior_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in prior_compiled
        for marker in ['get_pond_activity', 'Pond Activity', 'Before edit', 'After edit',
                       'pond-overview-status-doc', 'Load older activity']:
            assert any(marker.encode(e) in compiled for e in ['utf-8', 'utf-16le', 'latin-1']), marker
        result.update(certificate_matches_previous=True, permissions_unchanged=True,
                      backend_configuration_matches_previous=True, implementation_markers_present=True)
        results.append(result)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'DOC sits immediately below Running in the Pond Overview identity header; repeated days-of-culture line removed.',
            'Pond Activity is the fourth native text-only Your Ponds menu item; existing page and menu styling preserved.',
            'Four activity columns, farm-time date groups, newest-first paging, refresh and read-only detail sheets.',
            'Future database operations save complete Add/Edit/Delete snapshots in the same transaction, retaining removed quantities.',
            'Incomplete legacy logs are omitted. No historical reconstruction or changes to existing business records.',
            'Automatic inventory repricing is excluded; permissions hide inaccessible ponds and financial details.',
        ],
        'changed_application_inputs': changed,
        'source_sha256': source, 'source_unchanged_during_build': True,
        'affected_checks_passed': int(passed[1]), 'flutter_analysis': 'No issues found',
        'database_checks': checks, 'database_validation': 'Disposable local PostgreSQL/PostGIS with all current migrations.',
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'new_database_migration_required': True,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'legacy_logs_imported': False,
        'visual_evidence': 'preview/pond-activity-implemented-20261215',
        'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{r['sha256']}  {r['file']}\n" for r in results) +
        f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Pond Activity\n\n' + '\n'.join(report['changes']) + '\n\n'
        'REQUIRED DATABASE UPDATE\n'
        f'Open {update.name}, copy the entire file into a new Supabase SQL Editor query and Run once.\n'
        'Expected result: Pond Activity is ready. New pond changes will be recorded.\n'
        'Keep existing SQL queries and pond records. This migration creates a new activity journal without importing older audit logs.\n'
        'Activity starts when the SQL is applied, including subsequent writes from older app versions.\n'
        'The live backend was not changed by this build. The new activity screen needs this SQL before it can load.\n\n'
        'INSTALL\n'
        'Install the arm64-v8a APK over the current app on most phones. Use armeabi-v7a only for older 32-bit phones.\n'
        'Existing package and signing identity match the preceding APK; uninstalling the existing app is unnecessary.\n\n'
        f"VALIDATION\n{int(passed[1])} focused Flutter checks passed; Flutter analysis found no issues.\n"
        'Isolated database checks cover 12 feed entries across three ponds, edits/deletes, retries, failed saves, repricing, '\
        'reports, harvest, nursery transfers, deleted ponds, farm/pond/financial permissions and stable paging.\n'
        'APK signing, archive integrity, version codes, unchanged permissions, production configuration and source hashes verified.\n'
        'Physical-device installation and the full project test suite were not tested.\n'
    )
    print(json.dumps({'version': VERSION, 'checks_passed': int(passed[1]),
                      'required_sql': update.name, 'apks': results}, indent=2))


if __name__ == '__main__':
    main()
