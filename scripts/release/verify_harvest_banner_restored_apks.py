"""Verify restoration of the original Home Harvest Support banner."""

import hashlib
import json
import sys
import zipfile

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.57'
    release.BUILD = 266
    release.VARIANT = 'harvest-banner-restored'
    release.PREVIOUS_VERSION = '1.7.56'
    release.PREVIOUS_VARIANT = 'discussion-redesign'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.57-source-snapshot.json'
    release.CHANGE = (
        'Restored the original Home Harvest Support banner and plain teal '
        'Call us now arrow link, removing the gold filled button redesign.'
    )
    release.VISUAL_DIRECTORY = 'preview/harvest-banner-restored'
    release.IMPLEMENTATION_MARKERS = (
        'Call us now', 'community_edit_post', 'community_delete_own_post',
    )
    release.DATABASE_PREREQUISITE = (
        'No new database migration for this appearance restoration. '
        'The existing Ask Expert database update from 1.7.54 remains '
        'required if not already applied.'
    )
    if '--snapshot' not in sys.argv:
        root = release.MOBILE.parents[1]
        original = json.loads((release.RELEASE /
                               'BlueTrace-1.7.54-source-snapshot.json').read_text())
        name = 'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart'
        assert hashlib.sha256((root / name).read_bytes()).hexdigest() == original[name]
        visual = (release.RELEASE / 'BlueTrace-1.7.57-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            apk = release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
            with zipfile.ZipFile(apk) as archive:
                assert b'home-harvest-support-call' not in archive.read(f'lib/{abi}/libapp.so')
    release.main()
