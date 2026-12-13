"""Verify the compact pond sort label update against BlueTrace 1.7.43."""
from pathlib import Path
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.44'
    release.BUILD = 253
    release.VARIANT = 'pond-sort-label'
    release.PREVIOUS_VERSION = '1.7.43'
    release.PREVIOUS_VARIANT = 'pond-sort-empty-store'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.44-source.json')
    release.CHANGE = 'Show Sort By before a choice, then only DOC or Pond Name; reduce sort control and menu text from 14 to 13 while preserving per-account sorting.'
    release.VISUAL_DIRECTORY = 'preview/pond-sort-label-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'pond-list-sort', 'Sort By', 'pond-sort-',
        'empty-store-notice-', 'empty-add-store-',
    )
    release.DATABASE_PREREQUISITE = 'No new migration for this update. The Store package fields from 1.7.42 retain their existing 202611230001_store_purchase_packages.sql prerequisite.'
    release.main()
