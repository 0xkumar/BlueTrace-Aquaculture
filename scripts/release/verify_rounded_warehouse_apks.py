"""Verify the approved compact warehouse with slim rounded controls as signed updates."""

import argparse
from datetime import datetime, timezone
import json
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.77'
BUILD = 286
VARIANT = 'rounded-warehouse'
SNAPSHOT = RELEASE / f'BlueTrace-{VERSION}-source-snapshot.json'
DEFINES = RELEASE / '.warehouse-design-check/production-defines.json'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
        print(f'Recorded release inputs for BlueTrace {VERSION}.')
        return

    before = json.loads(SNAPSHOT.read_text())
    assert before == source_hashes(), 'Application inputs changed during build'
    farmer = MOBILE / 'lib/features/farmer'
    view = (farmer / 'inventory_stock_view.dart').read_text()
    table = (farmer / 'warehouse_stock_table.dart').read_text()
    pl = (farmer / 'store_pl_stock_view.dart').read_text()
    for source in [view, table, pl]:
        assert 'ExpansionTile' not in source and 'ExpansionPanel' not in source
    assert 'Your stock' in view and 'Across all categories' in view
    assert 'warehouse-stock-visibility-state' not in view
    assert 'widget.showOutOfStock || item.remaining > 0' in view
    assert 'WarehouseStockGroup' in view and 'WarehouseStockGroup' in pl
    assert 'GroupedRecordsStyle.header' in table
    assert 'GroupedRecordsStyle.radius' in table
    assert 'isArchived' not in view
    assert 'fontSize: 24,' in view
    assert 'width: 44,' in view and 'height: 20,' in view
    assert 'fontSize: 14,' in table and 'fontSize: 18,' not in table
    assert 'fontSize: 13,' in table
    design = (farmer / 'inventory_design.dart').read_text()
    assert 'Size.fromHeight(warehouseHeader ? 40 : 48)' in design
    assert 'const StadiumBorder()' in design
    assert 'MaterialTapTargetSize.padded' in design
    prior = json.loads((RELEASE / f'BlueTrace-{VERSION}-before-source.json').read_text())
    changed = {path for path in set(prior) | set(before) if prior.get(path) != before.get(path)}
    assert changed == {
        'apps/mobile_flutter/lib/features/farmer/inventory_design.dart',
        'apps/mobile_flutter/lib/features/farmer/inventory_stock_view.dart',
        'apps/mobile_flutter/lib/features/farmer/warehouse_stock_table.dart',
        'apps/mobile_flutter/pubspec.yaml',
    }, 'Unexpected application input changed'

    tests = (RELEASE / f'BlueTrace-{VERSION}-tests.log').read_text()
    count = int(re.search(r'\+(\d+): All tests passed!', tests).group(1))
    assert '[E]' not in tests
    visuals = (RELEASE / f'BlueTrace-{VERSION}-visual-tests.log').read_text()
    assert 'All tests passed!' in visuals and '[E]' not in visuals
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    config = json.loads(DEFINES.read_text())
    assert config.get('APP_ENV') == 'production'
    assert not any('SERVICE_ROLE' in key.upper() or 'SECRET' in key.upper() for key in config)
    public_config = [config[key].encode() for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    assert all(public_config)
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'BlueTrace-{VERSION}-{VARIANT}-live-{abi}.apk'
        shutil.copy2(built, target)
        result, compiled = inspect(target, abi)
        previous, old_compiled = inspect(
            RELEASE / f'BlueTrace-1.7.76-premium-warehouse-live-{abi}.apk', abi,
        )
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le'))
                   for marker in ['Your stock', 'Across all categories', 'warehouse-group-', 'warehouse-stock-visibility-track', 'warehouse-add-record'])
        result.update(certificate_matches_previous=True,
                      version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)

    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Approved compact warehouse: smaller stock numbers and Store value, tighter rows and category headers, slim rounded full-width record button, and smaller rounded stock visibility switch. Product text and 20px category separation retained; every table stays open.',
        'source_unchanged_during_build': True, 'source_sha256': before,
        'regression_checks_passed': count,
        'test_scope': 'Warehouse search, category navigation, permanent expansion, quantities and values, permissions, touch and keyboard visibility control, accessibility semantics, zero stock, product/PL purchases, refresh and FIFO balances.',
        'flutter_analysis': 'No issues found', 'full_test_suite_run': False,
        'visual_evidence': 'preview/warehouse-rounded-compact-implemented: actual Flutter widget renders at phone, tablet, landscape and enlarged-text sizes.',
        'additional_database_migration_required': False,
        'production_database_modified': False, 'installed_on_device': False,
        'testing_limit': 'Automated Flutter and signed APK checks; no physical Android installation or emulator run.',
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results))
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count, 'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
