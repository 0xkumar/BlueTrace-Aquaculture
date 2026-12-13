"""Verify the rechecked Harvest History release against BlueTrace 1.7.40."""

from pathlib import Path
import sys

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.41'
    release.BUILD = 250
    release.VARIANT = 'harvest-history-rechecked'
    release.PREVIOUS_VERSION = '1.7.40'
    release.PREVIOUS_VARIANT = 'harvest-history-actions'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.41-source.json')
    release.CHANGE = 'Rechecked shared Daily Inputs/History harvest edits and deletion; keep feedback above the Save footer when immediately changing entry points.'
    release.VISUAL_DIRECTORY = 'preview/harvest-history-actions-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'harvest-options-', 'Delete Harvest Record?', 'Harvest updated',
        'delete_harvest_observation', 'save_harvest_observation',
        'This harvest was removed or moved to another date. Return to History and refresh.',
    )
    release.DATABASE_PREREQUISITE = 'No new migration; the shared existing harvest backend was verified in isolated local Postgres, including authorization, totals, audit, stale revisions and concurrent entry paths.'
    if '--snapshot' not in sys.argv:
        database_checks = (release.RELEASE / 'BlueTrace-1.7.41-database-tests.log').read_text()
        assert 'PASS Harvest backend:' in database_checks
        assert 'PASS Harvest concurrency:' in database_checks
        assert 'FAIL' not in database_checks
    release.main()
