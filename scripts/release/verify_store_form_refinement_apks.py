"""Package the compact Store form with mandatory explicit category selection."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes
from verify_store_categories_apks import passed_tests

VERSION = '1.7.83'
BUILD = 292
SNAPSHOT = RELEASE / f'BlueTrace-{VERSION}-source-snapshot.json'
EXPECTED_CHANGED = {
    f'apps/mobile_flutter/{name}' for name in (
        'lib/features/farmer/compact_record_controls.dart',
        'lib/features/farmer/inventory_screen.dart',
        'lib/features/farmer/store_record_category_field.dart',
        'pubspec.yaml',
    )
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        SNAPSHOT.write_text(json.dumps(source_hashes(), indent=2) + '\n')
        print('Recorded final application inputs before the release build.')
        return
    snapshot = json.loads(SNAPSHOT.read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    before = json.loads((RELEASE / f'BlueTrace-{VERSION}-before-source.json').read_text())
    prior = json.loads((RELEASE / 'BlueTrace-1.7.82-build-verification.json').read_text())
    assert before == prior['source_sha256'], 'Unexpected changes since the preceding APK'
    changed = {p for p in set(before) | set(snapshot) if before.get(p) != snapshot.get(p)}
    assert changed == EXPECTED_CHANGED, changed ^ EXPECTED_CHANGED
    count = passed_tests(RELEASE / f'BlueTrace-{VERSION}-tests.log')
    captures = passed_tests(RELEASE / f'BlueTrace-{VERSION}-visual-tests.log')
    large_captures = passed_tests(RELEASE / f'BlueTrace-{VERSION}-visual-large-text-tests.log')
    assert 'No issues found!' in (RELEASE / f'BlueTrace-{VERSION}-analysis.log').read_text()
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert not any('SECRET' in k.upper() or 'SERVICE_ROLE' in k.upper() for k in config)
    public_config = [config[k].encode() for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'BlueTrace-{VERSION}-store-form-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        old, old_compiled = inspect(RELEASE / f'BlueTrace-1.7.82-store-category-fix-live-{abi}.apk', abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == offset + BUILD > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(v in compiled and v in old_compiled for v in public_config)
        assert compiled != old_compiled
        for marker in ['Select Category', 'Select a category', 'add_store_purchase_with_notice']:
            assert any(marker.encode(e) in compiled for e in ('utf-8', 'utf-16le'))
        result.update(certificate_matches_previous=True,
                      production_configuration_matches_previous=True,
                      version_code_exceeds_previous=True)
        results.append(result)
    migration = MOBILE.parents[1] / 'supabase/migrations/202612020001_store_product_selection_and_categories.sql'
    update = RELEASE / 'BlueTrace-1.7.81-database-update.sql'
    database_release = json.loads((RELEASE / 'BlueTrace-1.7.81-build-verification.json').read_text())
    assert migration.read_bytes() == update.read_bytes()
    assert hashlib.sha256(update.read_bytes()).hexdigest() == database_release['database_update_sha256']
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Compact Store-only controls; every new purchase starts with an empty category and Probiotics preview fields; explicit category selection is required before saving.',
        'source_unchanged_during_build': True, 'source_sha256': snapshot,
        'changed_application_inputs': sorted(changed),
        'regression_checks_passed': count,
        'visual_capture_tests_passed': captures + large_captures,
        'flutter_analysis': 'No issues found',
        'visual_evidence': 'preview/store-form-refined/phone and preview/store-form-refined/large-text: native Flutter widget renders.',
        'capture_viewports': [{'width': 390, 'text_scale': 1}, {'width': 320, 'text_scale': 1.4}],
        'new_database_migration_required': False,
        'required_prior_database_update': update.name,
        'required_prior_database_update_unchanged': True,
        'production_database_modified': False, 'installed_on_device': False,
        'apks': results,
    }
    (RELEASE / f'BlueTrace-{VERSION}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'BlueTrace-{VERSION}-SHA256SUMS.txt').write_text(''.join(
        f"{a['sha256']}  {a['file']}\n" for a in results))
    print(json.dumps({'version': VERSION, 'regression_checks_passed': count,
                      'verified_apks': results, 'new_database_migration_required': False}, indent=2))


if __name__ == '__main__':
    main()
