"""Verify the approved Compact classic Discussion and medium Ask Expert typography."""

import json
import sys
import zipfile

import verify_compact_expenses_apks as release

release.VERSION = '1.7.59'
release.BUILD = 268
release.VARIANT = 'compact-discussion'
release.PREVIOUS_VERSION = '1.7.58'
release.PREVIOUS_VARIANT = 'compact-expert-cards'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.59-source-snapshot.json'
release.CHANGE = (
    'Approved Compact classic Discussion: pale green question card with the '
    'earlier stronger 14px question, compact white reply cards with real '
    '13px medium text, one-level follow-up indents, and medium 14px Ask Expert '
    'question excerpts. Existing community behavior and private-Q&A removal retained.'
)
release.VISUAL_DIRECTORY = 'preview/discussion-compact-implemented'
release.IMPLEMENTATION_MARKERS = (
    'discussion-question-text', 'discussion-question-card',
    'discussion-reply-card-', 'reply-to-', 'Share your experience',
    'community_edit_post', 'community_delete_own_post',
)
release.DATABASE_PREREQUISITE = (
    'No new migration. Existing community and owner-action migrations remain '
    'prerequisites, including the previously supplied 1.7.54 update.'
)


def validate_app():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.58-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = {
        path for path in previous.keys() | current.keys()
        if previous.get(path) != current.get(path)
    }
    assert changed == {
        'apps/mobile_flutter/assets/fonts/NotoSans-Medium.ttf',
        'apps/mobile_flutter/lib/features/support/community_screens.dart',
        'apps/mobile_flutter/lib/features/support/discussion_page_design.dart',
        'apps/mobile_flutter/pubspec.yaml',
    }, changed
    retired = (
        'Earlier private questions', '/farmer/private-questions',
        '/technician/questions/private', 'expert_questions', 'expert_answers',
    )
    for root in [release.MOBILE / 'lib', release.MOBILE.parent / 'admin_nextjs']:
        files = root.rglob('*.dart') if root.name == 'lib' else (
            path for folder in ['app', 'components', 'lib']
            for path in (root / folder).rglob('*')
            if path.suffix in ['.ts', '.tsx'])
        for path in files:
            assert not any(value in path.read_text() for value in retired), path
    for abi in ['arm64-v8a', 'armeabi-v7a']:
        apk = release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        with zipfile.ZipFile(apk) as archive:
            compiled = archive.read(f'lib/{abi}/libapp.so')
            for value in retired:
                assert all(value.encode(encoding) not in compiled
                           for encoding in ['utf-8', 'utf-16le']), value
            manifest = json.loads(
                archive.read('assets/flutter_assets/FontManifest.json'))
            family = next(item for item in manifest
                          if item['family'] == 'Discussion Sans')
            assert len(family['fonts']) == 3, family
            medium = next(font for font in family['fonts']
                          if font.get('weight') == 500)
            assert medium['asset'] == 'assets/fonts/NotoSans-Medium.ttf'
            for font in family['fonts']:
                asset = font['asset']
                assert archive.read('assets/flutter_assets/' + asset) == (
                    release.MOBILE / asset).read_bytes()
    assert len(list((release.RELEASE.parent / release.VISUAL_DIRECTORY)
                    .glob('*.png'))) >= 12
    return changed


if __name__ == '__main__':
    changed = validate_app() if '--snapshot' not in sys.argv else set()
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.59-build-verification.json'
        report = json.loads(path.read_text())
        report.update(
            approved_compact_discussion_implemented=True,
            medium_ask_expert_questions_implemented=True,
            genuine_medium_font_bundled_and_matches_source=True,
            private_qa_absent_from_both_apks_and_app_source=True,
            source_changes_from_1_7_58=sorted(changed),
            regression_scope=(
                'Selected community, Discussion, owner-action, support and '
                'access tests. Includes question submission, nested reply '
                'posting, reports, likes, editing, deletion, permission guards '
                'and enlarged-text layouts. Full suite not rerun.'
            ),
            optional_parent_reference_jump_implemented=False,
            production_database_modified=False,
            installed_on_device=False,
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
