"""Verify the Treatment picker empty-category update against BlueTrace 1.7.44."""
from pathlib import Path
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.45'
    release.BUILD = 254
    release.VARIANT = 'treatment-store-empty'
    release.PREVIOUS_VERSION = '1.7.44'
    release.PREVIOUS_VARIANT = 'pond-sort-label'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.45-source.json')
    release.CHANGE = 'Hide empty Treatment categories and show one empty-state notice linking to Store Home for the current farm when no Treatment products exist.'
    release.VISUAL_DIRECTORY = 'preview/treatment-store-empty-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'Please Add the Product in the store. ', 'Open Store Home',
        'empty-store-notice-', 'empty-add-store-', 'pond-list-sort',
    )
    release.DATABASE_PREREQUISITE = 'No new migration for this update. The Store package fields from 1.7.42 retain their existing 202611230001_store_purchase_packages.sql prerequisite.'
    release.main()
