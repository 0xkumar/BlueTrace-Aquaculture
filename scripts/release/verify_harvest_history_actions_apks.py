"""Verify Harvest History Edit/Delete APKs against BlueTrace 1.7.39."""

from pathlib import Path

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.40'
    release.BUILD = 249
    release.VARIANT = 'harvest-history-actions'
    release.PREVIOUS_VERSION = '1.7.39'
    release.PREVIOUS_VARIANT = 'full-width-expenses'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.40-source.json')
    release.CHANGE = 'Harvest History menus open Edit on the exact saved record/date and Delete with Okay/Cancel confirmation, revision checks and refreshed totals.'
    release.VISUAL_DIRECTORY = 'preview/harvest-history-actions-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'harvest-options-', 'Delete Harvest Record?', 'Harvest updated',
        'delete_harvest_observation', 'save_harvest_observation',
        'This harvest was removed or moved to another date. Return to History and refresh.',
    )
    release.DATABASE_PREREQUISITE = 'Uses existing Harvest observation RPCs from 202610280002_harvest_observation_controls.sql; no new database migration.'
    release.main()
