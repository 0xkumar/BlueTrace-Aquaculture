"""Verify the saved pond sort and empty-category Store shortcut update."""
from pathlib import Path
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.43'
    release.BUILD = 252
    release.VARIANT = 'pond-sort-empty-store'
    release.PREVIOUS_VERSION = '1.7.42'
    release.PREVIOUS_VARIANT = 'store-fields'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.43-source.json')
    release.CHANGE = 'Remember per-account DOC/name pond sorting; provide category-specific empty-store messages and Add a Store Record links in Feed and Treatment.'
    release.VISUAL_DIRECTORY = 'preview/pond-sort-empty-store-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'pond-list-sort', 'Sort By: ', 'pond-sort-',
        'empty-store-notice-', 'empty-add-store-', 'Click here to add to Store.',
    )
    release.DATABASE_PREREQUISITE = 'No new migration for this update. The Store package fields from 1.7.42 retain their existing 202611230001_store_purchase_packages.sql prerequisite.'
    release.main()
