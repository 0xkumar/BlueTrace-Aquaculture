"""Verify the selected empty Existing Product state and lighter hints against BlueTrace 1.7.50."""
from pathlib import Path
import json
import re
import sys
import zipfile
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.51'
    release.BUILD = 260
    release.VARIANT = 'store-empty-selection-hints'
    release.PREVIOUS_VERSION = '1.7.50'
    release.PREVIOUS_VARIANT = 'store-empty-category-notice'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.51-source-snapshot.json'
    release.CHANGE = 'Keep Add Existing Product selected for empty categories and show only Date, choices and red notice; hide purchase fields and save action; lighten Store reference hints while preserving entered values and drafts.'
    release.VISUAL_DIRECTORY = 'preview/store-empty-selection-hints-implemented'
    release.IMPLEMENTATION_MARKERS = ('No Existing ', ' in the Store.', 'store-product-mode-empty-', 'Add Existing Product', 'store-manual-bag-weight')
    release.DATABASE_PREREQUISITE = 'No additional migration for this message change. The prior BlueTrace-1.7.49-database-update.sql remains required for custom Feed bag weights if not already applied.'
    if '--snapshot' not in sys.argv:
        config = json.loads(release.DEFINES.read_text())
        key = config['SUPABASE_PUBLISHABLE_KEY'].encode()
        pattern = (rb'sb_publishable_[A-Za-z0-9_-]+' if key.startswith(b'sb_publishable_')
                   else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk') as archive:
                compiled = archive.read(f'lib/{abi}/libapp.so')
            assert key in set(re.findall(pattern, compiled)), 'Compiled public key differs from the exact production configuration'
        visual = (release.RELEASE / 'BlueTrace-1.7.51-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual
    release.main()
