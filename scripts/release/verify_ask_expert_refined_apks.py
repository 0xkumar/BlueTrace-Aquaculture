"""Verify the approved smaller Ask Expert cards and matching Discussion question style."""

import json
import re
import sys
import zipfile

import verify_compact_expenses_apks as release

release.VERSION = '1.7.60'
release.BUILD = 269
release.VARIANT = 'ask-expert-refined'
release.PREVIOUS_VERSION = '1.7.59'
release.PREVIOUS_VARIANT = 'compact-discussion'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.60-source-snapshot.json'
release.CHANGE = (
    'Approved Ask Expert preview: exact Discussion question text style, '
    'slightly shorter cards with 10px padding, 26px avatars, tighter topic '
    'spacing and 8px gaps. Discussion screen and community behavior retained.'
)
release.VISUAL_DIRECTORY = 'preview/ask-expert-bold-compact-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Ask Expert', 'Search discussions', 'Ask a question',
    'discussion-question-text', 'discussion-question-card',
    'discussion-reply-card-', 'reply-to-',
    'community_edit_post', 'community_delete_own_post',
)
release.DATABASE_PREREQUISITE = (
    'No new migration. Existing community and owner-action migrations remain '
    'prerequisites, including the previously supplied 1.7.54 update.'
)


def validate_app():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.59-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = {
        path for path in previous.keys() | current.keys()
        if previous.get(path) != current.get(path)
    }
    assert changed == {
        'apps/mobile_flutter/lib/features/support/community_screens.dart',
        'apps/mobile_flutter/lib/features/support/discussion_page_design.dart',
        'apps/mobile_flutter/pubspec.yaml',
    }, changed
    source = (release.MOBILE / 'lib/features/support/community_screens.dart').read_text()
    preview_root = release.RELEASE.parent / 'preview/ask-expert-bold-compact'
    preview = (preview_root / 'ask_expert_preview.dart').read_text()
    preview = '\n'.join(preview.splitlines()[2:]) + '\n'
    normalize = lambda text: re.sub(r"import '[^']+';\n", '', text)
    assert normalize(source).replace(
        'style: DiscussionPageDesign.feedQuestion,',
        'style: DiscussionPageDesign.question,') == normalize(preview)
    backup = release.RELEASE / 'ui-rollback/1.7.60-before-ask-expert-refinement'
    before = (backup / 'apps/mobile_flutter/lib/features/support/community_screens.dart').read_text()
    thread = lambda text: text.split('class CommunityThreadScreen', 1)[1].split('class _Topic', 1)[0]
    assert thread(source) == thread(before), 'Discussion implementation changed'
    tokens = (release.MOBILE / 'lib/features/support/discussion_page_design.dart').read_text()
    assert 'static const feedQuestion = question;' in tokens
    retired = (
        'Earlier private questions', '/farmer/private-questions',
        '/technician/questions/private', 'expert_questions', 'expert_answers',
    )
    for path in (release.MOBILE / 'lib').rglob('*.dart'):
        assert not any(value in path.read_text() for value in retired), path
    for abi in ['arm64-v8a', 'armeabi-v7a']:
        apk = release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        with zipfile.ZipFile(apk) as archive:
            compiled = archive.read(f'lib/{abi}/libapp.so')
            for value in retired:
                assert all(value.encode(encoding) not in compiled
                           for encoding in ['utf-8', 'utf-16le']), value
            manifest = json.loads(archive.read('assets/flutter_assets/FontManifest.json'))
            family = next(item for item in manifest
                          if item['family'] == 'Discussion Sans')
            assert len(family['fonts']) == 3
            assert any(font.get('weight') == 500 for font in family['fonts'])
            for font in family['fonts']:
                asset = font['asset']
                assert archive.read('assets/flutter_assets/' + asset) == (
                    release.MOBILE / asset).read_bytes()
    assert len(list((release.RELEASE.parent / release.VISUAL_DIRECTORY)
                    .glob('*.png'))) >= 12
    for width in [390, 320, 768]:
        suffix = '' if width == 390 else f'-{width}'
        approved = preview_root / f'after{suffix}.png'
        actual = release.RELEASE.parent / release.VISUAL_DIRECTORY / f'discussions-{width}.png'
        assert approved.read_bytes() == actual.read_bytes(), (
            f'{width}px Ask Expert capture differs from approved preview')
    return changed


if __name__ == '__main__':
    changed = validate_app() if '--snapshot' not in sys.argv else set()
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.60-build-verification.json'
        report = json.loads(path.read_text())
        report.update(
            implementation_matches_approved_preview=True,
            ask_expert_captures_identical_to_approved_at_all_three_sizes=True,
            ask_expert_question_style_equals_discussion_question=True,
            discussion_implementation_unchanged=True,
            private_qa_absent_from_both_apks=True,
            discussion_font_assets_match_source=True,
            source_changes_from_1_7_59=sorted(changed),
            regression_scope=(
                'Selected community, Discussion, owner-action, support and '
                'access checks; actual widget captures at 390px, 320px with '
                '150% text and 768px. Full suite not rerun.'
            ),
            production_database_modified=False,
            installed_on_device=False,
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
