"""Verify Warehouse scrolling, shared Store typography and signed update APKs."""

import argparse
from datetime import datetime, timezone
import json
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.78'
BUILD = 287
VARIANT = 'warehouse-consistency'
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

    snapshot = json.loads(SNAPSHOT.read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    prior = json.loads((RELEASE / f'BlueTrace-{VERSION}-before-source.json').read_text())
    changed = {p for p in set(prior) | set(snapshot) if prior.get(p) != snapshot.get(p)}
    expected = {
        'inventory_design.dart', 'inventory_stock_view.dart',
        'purchase_ledger_widgets.dart', 'store_overview_view.dart',
        'store_pl_stock_view.dart', 'store_stock_history_screen.dart',
        'store_typography.dart', 'warehouse_stock_table.dart',
    }
    assert changed == {
        *(f'apps/mobile_flutter/lib/features/farmer/{name}' for name in expected),
        'apps/mobile_flutter/pubspec.yaml',
    }, 'Unexpected application input changed'

    farmer = MOBILE / 'lib/features/farmer'
    sources = {name: (farmer / name).read_text() for name in expected}
    stock = sources['inventory_stock_view.dart']
    update = stock.split('void didUpdateWidget(', 1)[1].split('void _scheduleJump(', 1)[0]
    assert 'showOutOfStock' not in update
    assert '_trackSection' not in stock and '_activeCategory' not in stock
    assert 'widget.showOutOfStock || item.remaining > 0' in stock
    for name in ['inventory_stock_view.dart', 'warehouse_stock_table.dart', 'store_pl_stock_view.dart']:
        assert 'ExpansionTile' not in sources[name] and 'ExpansionPanel' not in sources[name]
    for name in ['inventory_stock_view.dart', 'purchase_ledger_widgets.dart', 'store_pl_stock_view.dart']:
        assert 'StoreTypography.productName' in sources[name]
    assert 'StoreTypography.quantity' in sources['warehouse_stock_table.dart']
    assert 'StoreTypography.quantity' in sources['purchase_ledger_widgets.dart']
    for name in ['inventory_stock_view.dart', 'store_overview_view.dart']:
        assert 'StoreRecordAction(' in sources[name]
    assert 'minimumSize: const Size.fromHeight(48)' in sources['inventory_design.dart']
    assert 'const StadiumBorder()' in sources['inventory_design.dart']

    logs = {name: (RELEASE / f'BlueTrace-{VERSION}-{name}.log').read_text()
            for name in ['tests', 'visual-tests', 'analysis', 'scroll-before',
                         'scroll-after', 'text-and-action-tests']}
    count = int(re.search(r'\+(\d+): All tests passed!', logs['tests']).group(1))
    for name in ['tests', 'visual-tests', 'scroll-after', 'text-and-action-tests']:
        assert 'All tests passed!' in logs[name] and '[E]' not in logs[name], name
    assert 'Toggling visibility must not navigate away' in logs['scroll-before']
    assert 'Some tests failed.' in logs['scroll-before']
    assert 'No issues found!' in logs['analysis']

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
            RELEASE / f'BlueTrace-1.7.77-rounded-warehouse-live-{abi}.apk', abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le'))
                   for marker in ['Your stock', 'Across all categories', 'warehouse-group-',
                                  'warehouse-stock-visibility-track', 'warehouse-add-record',
                                  'store-add-record'])
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)

    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Visibility toggles retain scroll position without navigating to a category. Shared Purchase history and Warehouse typography for titles, products, quantities, supporting labels, filters and totals. Shared Store/Warehouse bottom action sizing; warehouse rounded ends retained.',
        'source_unchanged_during_build': True, 'source_sha256': snapshot,
        'changed_application_inputs': sorted(changed),
        'regression_checks_passed': count, 'flutter_analysis': 'No issues found',
        'scroll_regression_reproduced_before_fix': True,
        'scroll_verification': 'Four toggles at five offsets, including top and near bottom, at 390px, 320px/1.5x text and 768px. Original offset retained within 0.01px.',
        'typography_verification': 'Actual rendered text roles and bottom action dimensions compared across full Warehouse, Purchase history and Store home fixtures at 320px, 390px, 390px/2x text and 768px/1.5x text.',
        'test_scope': 'Store forms/navigation, Warehouse categories/search/permanent expansion, visibility/keyboard/semantics, product and PL purchases, permissions, refresh, FIFO, Purchase history dates/filters/totals and receipt details.',
        'visual_evidence': 'preview/warehouse-consistency-implemented: actual Flutter widget renders, including separate Purchase history and Store home captures.',
        'additional_database_migration_required': False,
        'production_database_modified': False, 'full_test_suite_run': False,
        'installed_on_device': False,
        'testing_limit': 'Automated Flutter and signed APK checks; no physical Android installation or emulator run.',
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results))
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count,
                      'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
