"""Verify the Store lifecycle update against the previous installable release."""
import hashlib
import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.68'
release.BUILD = 277
release.VARIANT = 'store-lifecycle'
release.PREVIOUS_VERSION = '1.7.67'
release.PREVIOUS_VARIANT = 'unique-store-products'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.68-source-snapshot.json'
release.CHANGE = (
    'Owner-only purchase deletion and dependency review; blocked purchase stock; '
    'closed-cycle and nursery protection; editable unused purchase packaging; '
    'pack variants and retirement; owner-only farm reset preserving setup and team.'
)
release.VISUAL_DIRECTORY = 'preview/store-lifecycle-implemented'
release.IMPLEMENTATION_MARKERS = (
    'get_store_purchase_dependencies', 'set_store_purchase_blocked',
    'set_store_variant_retired', 'delete_store_removal', 'reset_farm_data',
    'Purchase options', 'Block remaining stock', 'Reset farm data',
)
release.DATABASE_PREREQUISITE = (
    'Apply BlueTrace-1.7.68-database-update.sql after the BlueTrace 1.7.67 '
    'database update, or equivalent migrations through 202611260002. '
    'Installing this APK does not apply SQL or reset any farm.'
)


if __name__ == '__main__':
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.68-build-verification.json'
        report = json.loads(path.read_text())
        report['additional_database_migration_required'] = True
        sql = release.RELEASE / 'BlueTrace-1.7.68-database-update.sql'
        report['database_update_file'] = sql.name
        report['database_update_sha256'] = hashlib.sha256(sql.read_bytes()).hexdigest()
        database_log = (release.RELEASE / 'BlueTrace-1.7.68-database-tests.log').read_text()
        assert database_log.count('PASS ') == 9 and 'FAIL ' not in database_log
        report['database_checks'] = database_log.strip().splitlines()
        focused = (release.RELEASE / 'BlueTrace-1.7.68-focused-tests.log').read_text()
        assert '+35: All tests passed!' in focused and '[E]' not in focused
        ui = (release.RELEASE / 'BlueTrace-1.7.68-lifecycle-ui-tests.log').read_text()
        assert '+8: All tests passed!' in ui and '[E]' not in ui
        report['additional_focused_checks_passed'] = 35
        report['lifecycle_widget_checks_passed'] = 8
        report['testing_limit'] = 'No physical Android installation was available.'
        previous = json.loads((release.RELEASE / 'BlueTrace-1.7.67-source-snapshot.json').read_text())
        current = json.loads(release.SNAPSHOT.read_text())
        report['changed_application_inputs'] = sorted(
            key for key in previous.keys() | current.keys()
            if previous.get(key) != current.get(key)
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
        with (release.RELEASE / 'BlueTrace-1.7.68-SHA256SUMS.txt').open('a') as checksums:
            checksums.write(f"{report['database_update_sha256']}  {sql.name}\n")
