"""Verify guarded purchase deletion and APK update compatibility."""

import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.64'
release.BUILD = 273
release.VARIANT = 'delete-unused-purchases'
release.PREVIOUS_VERSION = '1.7.63'
release.PREVIOUS_VARIANT = 'store-locked-values'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.64-source-snapshot.json'
release.CHANGE = (
    'Delete Purchase appears to the left of Edit purchase only for a completely '
    'unused receipt. Confirm deletion, recheck farm access, ownership, revision '
    'and use under database locks, update stock/history/value and retain a '
    'private audit tombstone. Used purchases remain protected after returns.'
)
release.VISUAL_DIRECTORY = 'preview/store-purchase-deletion-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Delete Purchase', 'Delete Purchase?', 'delete_store_purchase',
    'purchase-detail-delete',
)
release.DATABASE_PREREQUISITE = (
    'Apply BlueTrace-1.7.64-database-update.sql to the live Supabase database '
    'before using the delete action. The APK does not install database migrations.'
)


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.63-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys()
                     if previous.get(name) != current.get(name))
    expected = {
        'apps/mobile_flutter/pubspec.yaml',
        'apps/mobile_flutter/lib/core/domain/store_edit_entry.dart',
        'apps/mobile_flutter/lib/features/farmer/purchase_journal_detail.dart',
        *('apps/mobile_flutter/lib/core/data/' + name for name in [
            'inventory_repository.dart', 'store_edit_repository.dart',
            'store_pl_repository.dart', 'store_pl_edit_repository.dart',
            'store_purchase_delete_repository.dart',
        ]),
    }
    assert set(changed) == expected, changed
    return changed


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.64-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['testing_limit'] = (
            'Flutter widget/repository tests and rendered widget captures; '
            'no physical Android device or emulator installation test.'
        )
        migration = release.MOBILE.parents[1] / 'supabase/migrations/202611260001_delete_unused_store_purchases.sql'
        update = release.RELEASE / 'BlueTrace-1.7.64-database-update.sql'
        assert migration.read_bytes() == update.read_bytes()
        database_checks = (release.RELEASE / 'BlueTrace-1.7.64-database-tests.log').read_text()
        assert 'FAIL ' not in database_checks
        assert 'PASS Purchase deletion:' in database_checks
        assert database_checks.count('PASS Concurrent purchase deletion:') == 2
        report.update(
            additional_database_migration_required=True,
            database_migration_applied_to_production=False,
            database_tests='Isolated local PostGIS; smoke, existing Store regressions and both consumption/deletion race outcomes passed',
            visual_popup_checks_passed=20,
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
