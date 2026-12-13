"""Verify explicit Feed selection and tap-triggered empty-Store APK updates."""
from pathlib import Path
import json
import re
import sys
import zipfile
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.47'
    release.BUILD = 256
    release.VARIANT = 'store-choice-empty-tap'
    release.PREVIOUS_VERSION = '1.7.46'
    release.PREVIOUS_VARIANT = 'store-package-counts'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.47-source.json')
    release.CHANGE = 'Start Feed Company/Brand at Select Feed; reveal one No Product is Available in Store notice only after an empty Feed/Treatment selector is tapped or PL From Store is selected; link Add to Store to current-farm Store Home. Repeat-purchase ideas are separate preview artifacts only.'
    release.VISUAL_DIRECTORY = 'preview/store-choice-empty-tap-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'Select Feed', 'No Product is Available in Store. ',
        'Add to Store', 'empty-store-notice-', 'empty-add-store-',
        'pond-list-sort',
    )
    release.DATABASE_PREREQUISITE = 'No new migration for this update. Earlier Store package fields retain the existing 202611230001_store_purchase_packages.sql prerequisite.'
    if '--snapshot' not in sys.argv:
        config = json.loads(release.DEFINES.read_text())
        key = config['SUPABASE_PUBLISHABLE_KEY'].encode()
        pattern = (rb'sb_publishable_[A-Za-z0-9_-]+' if key.startswith(b'sb_publishable_')
                   else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk') as archive:
                compiled = archive.read(f'lib/{abi}/libapp.so')
            assert key in set(re.findall(pattern, compiled)), 'Compiled public key differs from the exact production configuration'
    release.main()
