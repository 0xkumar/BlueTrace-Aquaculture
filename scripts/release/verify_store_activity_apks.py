"""Verify the Store Activity update against the preceding installable release."""
import hashlib
import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.69'
release.BUILD = 278
release.VARIANT = 'store-activity'
release.PREVIOUS_VERSION = '1.7.68'
release.PREVIOUS_VARIANT = 'store-lifecycle'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.69-source-snapshot.json'
release.CHANGE = (
    'Store three-dot menu with read-only Activity; compact date-grouped rows '
    'show activity, change time in farm timezone, and preserved actor name. '
    'Transactional events survive deleted purchases and reversals; stable pagination.'
)
release.VISUAL_DIRECTORY = 'preview/store-activity'
release.IMPLEMENTATION_MARKERS = (
    'get_store_activity', 'Activity', 'Changed by', 'Purchase deleted',
    'Load older activity', 'store-menu',
)
release.DATABASE_PREREQUISITE = (
    'Apply BlueTrace-1.7.69-database-update.sql after the BlueTrace 1.7.68 '
    'database update, or equivalent migrations through 202611270002. '
    'Installing this APK does not apply SQL.'
)

if __name__ == '__main__':
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.69-build-verification.json'
        report = json.loads(path.read_text())
        sql = release.RELEASE / 'BlueTrace-1.7.69-database-update.sql'
        report['additional_database_migration_required'] = True
        report['database_update_file'] = sql.name
        report['database_update_sha256'] = hashlib.sha256(sql.read_bytes()).hexdigest()
        checks = (release.RELEASE / 'BlueTrace-1.7.69-database-tests.log').read_text()
        assert checks.count('PASS ') >= 10 and 'FAIL ' not in checks
        report['database_checks'] = checks.strip().splitlines()
        report['testing_limit'] = 'No physical Android installation was available.'
        path.write_text(json.dumps(report, indent=2) + '\n')
        with (release.RELEASE / 'BlueTrace-1.7.69-SHA256SUMS.txt').open('a') as sums:
            sums.write(f"{report['database_update_sha256']}  {sql.name}\n")
