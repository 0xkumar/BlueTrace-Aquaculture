"""Verify the Store new/existing product update against BlueTrace 1.7.47."""
from pathlib import Path
import json
import re
import sys
import zipfile
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.48'
    release.BUILD = 257
    release.VARIANT = 'store-repeat-purchase'
    release.PREVIOUS_VERSION = '1.7.47'
    release.PREVIOUS_VARIANT = 'store-choice-empty-tap'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.48-source-snapshot.json'
    release.CHANGE = 'Add New Product / Add Existing Product radios in Feed, Probiotics, Minerals, Chemicals and Supplements. Empty categories retain New with a tap-triggered notice. Existing product selection fills the same editable form from the last purchase, leaves quantity empty and keeps today\'s date. Feed waits for company and code. PL, Other and purchase editing are unchanged.'
    release.VISUAL_DIRECTORY = 'preview/store-repeat-purchase-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'Add New Product', 'Add Existing Product',
        'store-existing-product-', 'store-existing-feed-brand-',
        'store-product-mode-empty-', 'Retry previous products',
    )
    release.DATABASE_PREREQUISITE = 'No new migration. Earlier Store package fields retain their existing 202611230001_store_purchase_packages.sql prerequisite.'
    if '--snapshot' not in sys.argv:
        config = json.loads(release.DEFINES.read_text())
        key = config['SUPABASE_PUBLISHABLE_KEY'].encode()
        pattern = (rb'sb_publishable_[A-Za-z0-9_-]+' if key.startswith(b'sb_publishable_')
                   else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk') as archive:
                compiled = archive.read(f'lib/{abi}/libapp.so')
            assert key in set(re.findall(pattern, compiled)), 'Compiled public key differs from the exact production configuration'
        visual = (release.RELEASE / 'BlueTrace-1.7.48-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual
    release.main()
