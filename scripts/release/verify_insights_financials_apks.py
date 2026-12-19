"""Verify the Insights typography, financial breakdown and signed APK update."""

from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes
from verify_pond_defaults_navigation_apks import permissions

VERSION, BUILD = '1.8.26', 335
STEM = f'BlueTrace-{VERSION}'


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application changed during APK build'
    before = json.loads((RELEASE / 'ui-rollback/1.8.26-before-insights-financials/application-inputs.json').read_text())
    changed = sorted(key for key in set(source) | set(before) if source.get(key) != before.get(key))
    assert changed == [
        'apps/mobile_flutter/lib/core/data/app_repository.dart',
        'apps/mobile_flutter/lib/core/models/models.dart',
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/lib/features/farmer/pond_insights_sections.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    tests = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    passed = re.search(r'\+(\d+)(?: ~\d+)?: All tests passed!', tests)
    assert passed and '[E]' not in tests
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    database = (RELEASE / f'{STEM}-database-tests.log').read_text()
    checks = ['current database migrations apply locally.', 'pond_insights_financial_details_smoke',
              'farm_value_price_policy_smoke', 'persistent_reference_prices_smoke',
              'nursery_calculation_consistency_smoke', 'pond_preparation_smoke']
    assert database.splitlines() == [f'PASS {check}' for check in checks], database
    migration = ROOT / 'supabase/migrations/202612150003_pond_insights_financial_details.sql'
    update = RELEASE / f'{STEM}-insights-financials-update.sql'
    assert migration.read_bytes() == update.read_bytes()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-insights-financials-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.25-all-ponds-order-live-{abi}.apk'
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
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ('get_pond_insight_financials', 'valuation_count', 'valuation_price_per_kg',
                       'PL Cost', 'Other Expenses', 'Calculated count', 'Calculated price', 'Estimated Stock Value'):
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True,
                        implementation_markers_present=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Darker Growth and Financials text with larger main labels and smaller supporting text.',
            'Separate PL Cost and Other Expenses, retaining existing totals and nursery allocations.',
            'Exact valuation count and selected price displayed above Estimated Stock Value.',
            'Removed the estimate/revenue footer as requested.',
        ],
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True, 'affected_checks_passed': int(passed[1]),
        'flutter_analysis': 'No issues found', 'database_checks': checks,
        'database_validation': 'All current migrations and five smoke suites passed in disposable local Postgres with network disabled.',
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'new_database_migration_required': True,
        'before_database_update': 'Operational insights and existing financial totals remain available; new PL/non-PL breakdown and valuation basis show unavailable.',
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'visual_evidence': 'preview/pond-insights-financials-implemented-20261215/growth-financials.png',
        'full_suite_repeated': False, 'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks) +
        f"{report['database_update_sha256']}  {update.name}\n")
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Pond Insights Financials\n\n' + '\n'.join(report['changes']) + '\n\n'
        f'1. Run {update.name} once in the Supabase SQL Editor.\n'
        'Expected result: Pond Insights financial details are ready.\n'
        'The update adds read-only financial functions and preserves the current stock valuation policy.\n'
        'It does not modify pond records. The live database has not been changed by this build.\n'
        '2. Install the matching APK over your existing app.\n'
        'Until the SQL update is applied, the additional breakdown and valuation fields display a dash.\n\n'
        f'{int(passed[1])} focused Flutter checks passed; static analysis found no issues.\n'
        'All current migrations and five database smoke suites passed in isolated local Postgres.\n'
        'Package, increasing version codes, existing signing certificate, APK integrity and backend configuration verified.\n'
        'Physical-device installation and the full project test suite were not tested.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(passed[1]),
                      'database_update': update.name, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
