"""Verify the full-width Expenses fields release against BlueTrace 1.7.38."""

from pathlib import Path

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.39'
    release.BUILD = 248
    release.VARIANT = 'full-width-expenses'
    release.PREVIOUS_VERSION = '1.7.38'
    release.PREVIOUS_VARIANT = 'compact-expenses'
    release.SNAPSHOT = Path('/tmp/bluetrace-1.7.39-source.json')
    release.CHANGE = 'Other Expenses fields fill the card width, with Amount below Expense Type, a compact expanding Note and the existing Feed-style outline.'
    release.VISUAL_DIRECTORY = 'preview/other-expenses-full-width-implemented'
    release.main()
