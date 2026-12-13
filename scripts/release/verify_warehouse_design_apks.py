"""Verify the approved Warehouse Stock design as a signed update to 1.7.74."""

import argparse
import hashlib
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.75'
BUILD = 284
VARIANT = 'warehouse-design'
SNAPSHOT = RELEASE / f'BlueTrace-{VERSION}-source-snapshot.json'
DEFINES = RELEASE / '.warehouse-design-check/production-defines.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
        print(f'Recorded build inputs for BlueTrace {VERSION}.')
        return

    before = json.loads(SNAPSHOT.read_text())
    assert before == source_hashes(), 'Application source changed during build'
    source = (MOBILE / 'lib/features/farmer/inventory_screen.dart').read_text()
    assert 'InventoryWarehouseScreen._archived(' not in source
    assert "'store/warehouse-browse/${widget.farm.id}'" in source
    view = (MOBILE / 'lib/features/farmer/inventory_stock_view.dart').read_text()
    assert 'warehouse-show-out-of-stock' in view
    assert 'warehouse-jump-' not in view and 'ChoiceChip' not in view
    assert 'warehouse-stock-visibility-state' in view
    assert 'Remaining stock across all categories' in view
    assert 'color: InventoryPalette.blue' in view
    assert 'widget.showOutOfStock || item.remaining > 0' in view
    assert 'isArchived' not in view
    purchases = (MOBILE / 'lib/features/farmer/inventory_product_purchases_sheet.dart').read_text()
    assert 'Archive product' not in purchases and 'Restore product' not in purchases
    tests = (RELEASE / f'BlueTrace-{VERSION}-tests.log').read_text()
    count = int(re.search(r'\+(\d+): All tests passed!', tests).group(1))
    assert '[E]' not in tests
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    config = json.loads(DEFINES.read_text())
    assert config.get('APP_ENV') == 'production'
    public_config = [config[key].encode() for key in (
        'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY',
    )]
    assert all(public_config)

    reset = (MOBILE / 'lib/core/data/farm_reset_repository.dart').read_text()
    assert 'reset_farm_data_completely' in reset and "preview['reset_mode'] != 'delete_all'" in reset
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'BlueTrace-{VERSION}-{VARIANT}-live-{abi}.apk'
        shutil.copy2(built, target)
        result, compiled = inspect(target, abi)
        previous, old_compiled = inspect(
            RELEASE / f'BlueTrace-1.7.74-complete-farm-reset-live-{abi}.apk', abi,
        )
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        result.update(
            certificate_matches_previous=True,
            version_code_exceeds_previous=True,
            production_configuration_matches_previous=True,
        )
        results.append(result)

    report = {
        'version': VERSION,
        'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Approved Warehouse Stock design: solid brand-teal value card, styled On/Off visibility bar and no category chips. Preserves Store category shortcuts into the unified list, stock values, permissions and previous reset behavior.',
        'source_unchanged_during_build': True,
        'source_sha256': before,
        'regression_checks_passed': count,
        'test_scope': 'Farm reset repository, live RPC protocol, confirmation, retries and responsive UI; Store lifecycle; unified warehouse, overview, product purchases and PL.',
        'flutter_analysis': 'No issues found',
        'full_test_suite_run': False,
        'visual_evidence': 'preview/warehouse-approved-design-implemented: actual Flutter widget renders at phone, tablet, landscape and enlarged-text sizes.',
        'screen_checks': ['320px / 1.5 text', '390px / 2.0 text', '844x390 landscape', '768x1024 tablet', '1024x768 / 1.3 text', '390px / 2.0 bold text'],
        'additional_database_migration_required': False,
        'database_prerequisite': 'No SQL changes in this UI release. The earlier 1.7.74 database update remains required for Complete Farm Reset.',
        'production_database_modified': False,
        'installed_on_device': False,
        'testing_limit': 'Automated Flutter and APK checks; no physical Android installation or emulator run.',
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(
        json.dumps(report, indent=2) + '\n',
    )
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results
    ))
    print(json.dumps({'version': VERSION, 'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
