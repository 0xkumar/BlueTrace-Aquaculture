"""Verify the simplified Farm Reset release against the previous signed APKs."""
import hashlib
import json
import sys
from pathlib import Path

import verify_compact_expenses_apks as release

release.VERSION = '1.7.71'
release.BUILD = 280
release.VARIANT = 'farm-reset'
release.PREVIOUS_VERSION = '1.7.70'
release.PREVIOUS_VARIANT = 'store-activity-details'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.71-source-snapshot.json'
release.DEFINES = Path('/tmp/bluetrace-farm-reset-defines.json')
release.CHANGE = (
    'Minimal white Farm Reset page with concise cleared/kept summaries, '
    'expandable details and exact-name confirmation. Reset handles repeated '
    'historical pond names, preserves current scope, retries safely and refreshes drafts.'
)
release.VISUAL_DIRECTORY = 'preview/farm-reset-redesign'
release.IMPLEMENTATION_MARKERS = (
    'Cleared', 'Kept', 'Reset details', 'Enter the farm name to confirm.',
    'reset_farm_data', 'reset-farm-name', 'Keep farm data',
)
release.DATABASE_PREREQUISITE = (
    'Apply BlueTrace-1.7.71-database-update.sql after the BlueTrace 1.7.70 '
    'database update, or equivalent migrations through 202611290001. '
    'Installing the APK does not apply SQL or reset any farm.'
)

if __name__ == '__main__':
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.71-build-verification.json'
        report = json.loads(path.read_text())
        sql = release.RELEASE / 'BlueTrace-1.7.71-database-update.sql'
        migration = release.RELEASE.parent / 'supabase/migrations/202611290002_farm_reset_pond_history.sql'
        assert sql.read_bytes() == migration.read_bytes()
        checks = (release.RELEASE / 'BlueTrace-1.7.71-database-tests.log').read_text()
        assert checks.count('PASS ') >= 12 and 'FAIL ' not in checks
        report.update(
            additional_database_migration_required=True,
            database_update_file=sql.name,
            database_update_sha256=hashlib.sha256(sql.read_bytes()).hexdigest(),
            database_checks=checks.strip().splitlines(),
            testing_limit='No physical Android installation was available.',
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
        with (release.RELEASE / 'BlueTrace-1.7.71-SHA256SUMS.txt').open('a') as sums:
            sums.write(f"{report['database_update_sha256']}  {sql.name}\n")
