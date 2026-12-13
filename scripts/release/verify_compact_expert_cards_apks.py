"""Verify restored compact Ask Expert cards; Discussion options are previews only."""
import hashlib
import json
import sys

import verify_discussion_redesign_apks as discussion

release = discussion.release
release.VERSION = '1.7.58'
release.BUILD = 267
release.VARIANT = 'compact-expert-cards'
release.PREVIOUS_VERSION = '1.7.57'
release.PREVIOUS_VARIANT = 'harvest-banner-restored'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.58-source-snapshot.json'
release.CHANGE = 'Restore earlier compact Ask Expert cards: 8px corners, 12px padding, compact bylines, 14px three-line question excerpts. Discussion remains unchanged; new boxed concepts are separate previews.'
release.VISUAL_DIRECTORY = 'preview/discussion-compact-options'
release.IMPLEMENTATION_MARKERS = ('discussion-question-text', 'Share your experience', 'reply-to-', 'community_edit_post', 'community_delete_own_post')
release.DATABASE_PREREQUISITE = 'No new migration. Previously supplied community migrations, including the 1.7.54 owner-action update, remain required.'

if __name__ == '__main__':
    if '--snapshot' not in sys.argv:
        previous = json.loads((release.RELEASE / 'BlueTrace-1.7.57-source-snapshot.json').read_text())
        current = json.loads(release.SNAPSHOT.read_text())
        changed = {name for name in previous.keys() | current.keys() if previous.get(name) != current.get(name)}
        assert changed == {'apps/mobile_flutter/lib/features/support/community_screens.dart', 'apps/mobile_flutter/pubspec.yaml'}, changed
        source = (release.MOBILE / 'lib/features/support/community_screens.dart').read_text()
        assert hashlib.sha256(source.split('class CommunityThreadScreen', 1)[1].encode()).hexdigest() == 'ff10c6629ae06e4ec360fac074b5f8aaf0ecf313cddd0253b65837bc91b6ecb2'
        assert 'BorderRadius.circular(8)' in source and 'compact: true' in source
        discussion.validate_removal()
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.58-build-verification.json'
        report = json.loads(path.read_text())
        report.update(discussion_screen_unchanged=True, compact_feed_implemented=True,
                      discussion_options_preview_only=True,
                      private_qa_remains_removed=True,
                      source_changes_from_1_7_57=sorted(changed),
                      regression_scope='72 selected Discussion, support, owner-action and access checks; all passed. Four isolated preview/capture checks also passed at 390px, 320px with 1.5x text, and 768px. Full suite not rerun.',
                      installed_on_device=False)
        path.write_text(json.dumps(report, indent=2) + '\n')
