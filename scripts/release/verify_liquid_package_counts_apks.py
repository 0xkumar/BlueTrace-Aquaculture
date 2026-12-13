"""Verify liquid package display and the signed BlueTrace update APKs."""

import argparse
from datetime import datetime, timezone
import json
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.80'
BUILD = 289
VARIANT = 'liquid-package-counts'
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
    assert changed == {
        'apps/mobile_flutter/lib/features/farmer/inventory_product_stock_view.dart',
        'apps/mobile_flutter/lib/features/farmer/inventory_stock_view.dart',
        'apps/mobile_flutter/pubspec.yaml',
    }, 'Unexpected application input changed'

    farmer = MOBILE / 'lib/features/farmer'
    helper = (farmer / 'inventory_product_stock_view.dart').read_text()
    stock = (farmer / 'inventory_stock_view.dart').read_text()
    assert "!['kg', 'L'].contains(item.unit)" in helper
    assert 'weight == null' in helper and '!weight.isFinite' in helper and 'weight <= 0' in helper
    assert 'quantity / weight' in helper
    assert "'Pack size unavailable'" in stock
    update = stock.split('void didUpdateWidget(', 1)[1].split('void _scheduleJump(', 1)[0]
    assert 'showOutOfStock' not in update
    assert '_trackSection' not in stock and '_activeCategory' not in stock
    assert 'ExpansionTile' not in stock and 'ExpansionPanel' not in stock

    logs = {name: (RELEASE / f'BlueTrace-{VERSION}-{name}.log').read_text()
            for name in ['tests', 'visual-tests', 'analysis', 'liquid-before']}
    for name in ['tests', 'visual-tests']:
        assert 'All tests passed!' in logs[name] and '[E]' not in logs[name], name
    count = int(re.search(r'\+(\d+): All tests passed!', logs['tests']).group(1))
    visual_count = int(re.search(r'\+(\d+): All tests passed!', logs['visual-tests']).group(1))
    assert 'No issues found!' in logs['analysis']
    assert "Expected: '4 Bottles'" in logs['liquid-before']
    assert 'Actual: <null>' in logs['liquid-before'] and 'Some tests failed.' in logs['liquid-before']
    assert 'Chemicals liquid packages use recorded bottle and drum sizes' in logs['tests']
    assert 'missing or invalid liquid pack sizes never invent a count' in logs['tests']
    assert 'visibility toggles preserve scroll position' in logs['tests']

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
            RELEASE / f'BlueTrace-1.7.79-compact-store-controls-live-{abi}.apk', abi)
        assert result['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > previous['version_code']
        assert result['certificate_sha256'] == previous['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le'))
                   for marker in ['Pack size unavailable', 'Your stock', 'Across all categories',
                                  'warehouse-stock-visibility-track', 'warehouse-add-record'])
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)

    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Saved litre package sizes now produce package descriptions and counts, like kg packages. Litre stock without usable package size shows Pack size unavailable.',
        'source_unchanged_during_build': True, 'source_sha256': snapshot,
        'changed_application_inputs': sorted(changed),
        'regression_checks_passed': count, 'visual_capture_tests_passed': visual_count,
        'flutter_analysis': 'No issues found', 'bug_reproduced_before_fix': True,
        'package_verification': 'kg bags and litre bottles, drums and cans; fractional and zero balances; invalid/missing package sizes; Chemicals UI at 390px, 320px/1.5x text and 768px.',
        'retained_behaviour': 'Stable out-of-stock toggle scrolling, open category tables, compact search/filter controls, readable quantities and shared Store typography.',
        'test_scope': 'Warehouse display/search/visibility, product and PL purchase details, FIFO remaining quantities, purchase history, journal, and package purchase form saving/editing.',
        'visual_evidence': 'preview/liquid-package-counts-implemented: actual Flutter widget renders, including chemical-packages.png.',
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
                      'visual_capture_tests_passed': visual_count, 'verified_apks': results}, indent=2))


if __name__ == '__main__':
    main()
