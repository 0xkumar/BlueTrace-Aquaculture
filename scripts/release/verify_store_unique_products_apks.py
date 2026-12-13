"""Verify farm-wide unique Store products and existing Feed autofill."""
import hashlib
import json
import sys
import verify_compact_expenses_apks as release

release.VERSION = '1.7.67'
release.BUILD = 276
release.VARIANT = 'unique-store-products'
release.PREVIOUS_VERSION = '1.7.66'
release.PREVIOUS_VARIANT = 'purchase-edit-limits'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.67-source-snapshot.json'
release.CHANGE = ('One Store product definition per normalized name across every category of a farm. '
 'Feed matches company plus code in New Product and fills fixed bag size. '
 'Typed names, suggestion choices and saves resolve saved products, including zero-stock products. '
 'Cross-category matches open the saved category; packaging, weight and unit remain fixed.')
release.VISUAL_DIRECTORY = 'preview/store-unique-products-implemented'
release.IMPLEMENTATION_MARKERS = ('Saved product details loaded.', 'Checking saved products',
 'Could not check saved products.', 'Use Add Existing Product with its saved packaging',
 'Product details are fixed.', 'Delete Purchase')
release.DATABASE_PREREQUISITE = ('Apply BlueTrace-1.7.67-database-update.sql in Supabase before using this release. '
 'It includes the 1.7.64 unused-purchase deletion prerequisite and 1.7.67 farm-wide uniqueness migration. '
 'First saved definitions keep their names; duplicate development products receive distinct numbered names. '
 'No live database was changed in this workspace.')

def validate_source():
    previous = json.loads((release.RELEASE / 'BlueTrace-1.7.66-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys() if previous.get(name) != current.get(name))
    expected = {'apps/mobile_flutter/pubspec.yaml', *('apps/mobile_flutter/lib/' + name for name in [
        'core/data/inventory_repository.dart', 'core/data/store_edit_repository.dart',
        'core/domain/store_product_name.dart', 'core/domain/store_repeat_purchase.dart',
        'features/farmer/inventory_screen.dart', 'features/farmer/store_product_name_field.dart'])}
    assert set(changed) == expected, changed
    return changed

if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.67-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['additional_database_migration_required'] = True
        report['database_migration_applied_to_production'] = False
        report['testing_limit'] = 'Native Flutter widgets and repositories; no physical Android installation test.'
        log = (release.RELEASE / 'BlueTrace-1.7.67-native-captures.log').read_text()
        assert '+2: All tests passed!' in log and '[E]' not in log
        captures = sorted((release.MOBILE.parents[1] / release.VISUAL_DIRECTORY).glob('*.png'))
        assert len(captures) == 92, len(captures)
        report['native_capture_checks_passed'] = 2
        report['native_screenshot_count'] = len(captures)
        db_log = (release.RELEASE / 'BlueTrace-1.7.67-database-tests.log').read_text()
        assert db_log.count('PASS ') == 3 and 'FAIL ' not in db_log
        report['database_tests'] = db_log.strip().splitlines()
        sql = release.RELEASE / 'BlueTrace-1.7.67-database-update.sql'
        report['database_update_sha256'] = hashlib.sha256(sql.read_bytes()).hexdigest()
        path.write_text(json.dumps(report, indent=2) + '\n')
