"""Verify the Home Harvest Support button release and upgrade compatibility."""

import json
import sys

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.55'
    release.BUILD = 264
    release.VARIANT = 'harvest-button'
    release.PREVIOUS_VERSION = '1.7.54'
    release.PREVIOUS_VARIANT = 'community-owner-actions'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.55-source-snapshot.json'
    release.CHANGE = (
        'Home Harvest Support Call us now button: gold #F4B942, dark #102F35 '
        'text and trailing arrow, 12px corners, semibold label and pressed '
        '#E5A72B background.'
    )
    release.VISUAL_DIRECTORY = 'preview/harvest-button-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'home-harvest-support-call', 'Call us now',
        'community_edit_post', 'community_delete_own_post',
    )
    release.DATABASE_PREREQUISITE = (
        'No new database migration for this button change. '
        'BlueTrace-1.7.54-database-update.sql remains required for the '
        'previously delivered Ask Expert author actions if not already applied.'
    )
    if '--snapshot' not in sys.argv:
        visual_log = (release.RELEASE / 'BlueTrace-1.7.55-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual_log
        colours = json.loads((release.MOBILE.parents[1] /
                              release.VISUAL_DIRECTORY / 'colour-checks.json').read_text())
        for state, expected in [('normal', '#F4B942'), ('pressed', '#E5A72B')]:
            assert colours[state]['background'] == expected
            assert colours[state]['foreground'] == '#102F35'
            assert colours[state]['contrast_ratio'] >= 4.5
            assert all(colours[state][f'exact_background_pixels_{width}'] > 10000
                       for width in [390, 320])
    release.main()
