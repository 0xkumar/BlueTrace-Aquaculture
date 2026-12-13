"""Verify the bag/package-count purchase update against BlueTrace 1.7.45."""
from pathlib import Path
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.46'
    release.BUILD = 255
    release.VARIANT = 'store-package-counts'
    release.PREVIOUS_VERSION = '1.7.45'
    release.PREVIOUS_VARIANT = 'treatment-store-empty'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.46-source.json')
    release.CHANGE = 'Count purchased Feed bags after bag weight and show dynamic company/feed labels; count Treatment packages with Weight of One and Price of One labels; calculate count-based cost and preserve kg/L stock.'
    release.VISUAL_DIRECTORY = 'preview/store-package-counts-implemented'
    release.IMPLEMENTATION_MARKERS = (
        ' Bags Purchased', 'Weight of One ', 'Total Number of ',
        'Price of One ', 'store-manual-feed-number',
        'Please Add the Product in the store. ', 'pond-list-sort',
    )
    release.DATABASE_PREREQUISITE = 'No new migration for this update. New package counts are converted to kg/L using the existing purchase API. The Store package fields from 1.7.42 retain their existing 202611230001_store_purchase_packages.sql prerequisite.'
    release.main()
