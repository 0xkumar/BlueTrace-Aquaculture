"""Package and verify the approved Store category/lifecycle Android update."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.81'
BUILD = 290
VARIANT = 'store-categories'
SNAPSHOT = RELEASE / f'BlueTrace-{VERSION}-source-snapshot.json'
MIGRATION = MOBILE.parents[1] / 'supabase/migrations/202612020001_store_product_selection_and_categories.sql'
CONFIG = RELEASE / '.warehouse-design-check/production-defines.json'
EXPECTED_CHANGED = {
    f'apps/mobile_flutter/{path}' for path in (
        'lib/core/data/inventory_repository.dart',
        'lib/core/data/store_edit_repository.dart',
        'lib/core/data/store_product_lifecycle_repository.dart',
        'lib/core/data/store_purchase_delete_repository.dart',
        'lib/core/domain/store_edit_entry.dart',
        'lib/core/domain/store_product_visibility.dart',
        'lib/core/domain/store_repeat_purchase.dart',
        'lib/features/farmer/inventory_screen.dart',
        'lib/features/farmer/inventory_stock_view.dart',
        'lib/features/farmer/store_pl_purchase_form.dart',
        'lib/features/farmer/store_product_name_field.dart',
        'lib/features/farmer/store_record_category_field.dart',
        'pubspec.yaml',
    )
}


def passed_tests(log):
    text = log.read_text()
    match = re.search(r'\+(\d+)(?:\s+~\d+)?: All tests passed!', text)
    assert match and '[E]' not in text, f'Tests did not pass: {log}'
    return int(match.group(1))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
        print('Recorded final application inputs before the release build.')
        return
    snapshot = json.loads(SNAPSHOT.read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during the build'
    before = json.loads((RELEASE / f'BlueTrace-{VERSION}-before-source.json').read_text())
    changed = {p for p in set(before) | set(snapshot) if before.get(p) != snapshot.get(p)}
    assert changed == EXPECTED_CHANGED, f'Unexpected application changes: {changed ^ EXPECTED_CHANGED}'
    count = passed_tests(RELEASE / f'BlueTrace-{VERSION}-tests.log')
    visual_count = passed_tests(RELEASE / f'BlueTrace-{VERSION}-visual-tests.log')
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    database = (RELEASE / f'BlueTrace-{VERSION}-database-tests.log').read_text()
    assert 'FAIL' not in database and database.count('PASS ') == 6
    concurrency = (RELEASE / f'BlueTrace-{VERSION}-database-concurrency.log').read_text()
    assert concurrency.count('PASS ') == 3 and 'Traceback' not in concurrency
    config = json.loads(CONFIG.read_text())
    assert config['APP_ENV'] == 'production'
    assert not any('SECRET' in key.upper() or 'SERVICE_ROLE' in key.upper() for key in config)
    public_config = [config[key].encode() for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'BlueTrace-{VERSION}-{VARIANT}-live-{abi}.apk'
        shutil.copy2(built, target)
        result, compiled = inspect(target, abi)
        old, old_compiled = inspect(RELEASE / f'BlueTrace-1.7.80-liquid-package-counts-live-{abi}.apk', abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        for marker in ['Select Category', 'add_store_purchase_with_notice', 'category_only',
                       'out_of_stock_since', 'selection_hidden']:
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True,
                      requested_implementation_markers_present=True)
        results.append(result)
    update = RELEASE / f'BlueTrace-{VERSION}-database-update.sql'
    shutil.copy2(MIGRATION, update)
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Single Store form with category second; warning-only duplicates; deleted-unused cleanup; per-pack six-month expiry; purchase-specific category edits with unchanged prior pond usage.',
        'source_unchanged_during_build': True, 'source_sha256': snapshot,
        'changed_application_inputs': sorted(changed),
        'regression_checks_passed': count, 'visual_capture_tests_passed': visual_count,
        'flutter_analysis': 'No issues found',
        'database_checks_passed': 6, 'concurrency_checks_passed': 3,
        'visual_evidence': 'preview/store-category-dropdown-implemented: native Flutter widget renders.',
        'additional_database_migration_required': True,
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'production_database_modified': False, 'installed_on_device': False,
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in results) +
        f"{report['database_update_sha256']}  {update.name}\n")
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count,
                      'verified_apks': results, 'database_update_required': update.name}, indent=2))


if __name__ == '__main__':
    main()
