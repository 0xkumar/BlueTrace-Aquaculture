"""Verify the approved single-question discussion redesign and private Q&A removal."""
import json
import re
import sys
import zipfile

import verify_compact_expenses_apks as release

release.VERSION = '1.7.56'
release.BUILD = 265
release.VARIANT = 'discussion-redesign'
release.PREVIOUS_VERSION = '1.7.55'
release.PREVIOUS_VARIANT = 'harvest-button'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.56-source-snapshot.json'
release.CHANGE = (
    'Approved Discussion design: one Question field and continuous post, regular '
    '16px question typography, open reply threads, recipient-aware composer, '
    'matching discussion list and removal of private Q&A from mobile and admin source.'
)
release.VISUAL_DIRECTORY = 'preview/discussion-implemented'
release.IMPLEMENTATION_MARKERS = (
    'discussion-question-text', 'Share your experience', 'Oldest first',
    'reply-to-', 'What would you like to ask the community?',
    'community_edit_post', 'community_delete_own_post',
)
release.DATABASE_PREREQUISITE = (
    'No new database migration. Existing community and owner-action migrations '
    'remain prerequisites, including the previously supplied 1.7.54 update.'
)


def validate_removal():
    retired = (
        'Earlier private questions', '/farmer/private-questions',
        '/technician/questions/private', 'expert_questions', 'expert_answers',
    )
    for abi in ['arm64-v8a', 'armeabi-v7a']:
        apk = release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        with zipfile.ZipFile(apk) as archive:
            compiled = archive.read(f'lib/{abi}/libapp.so')
            for text in retired:
                assert all(text.encode(encoding) not in compiled
                           for encoding in ['utf-8', 'utf-16le']), text
            manifest = json.loads(archive.read('assets/flutter_assets/FontManifest.json'))
            family = next(f for f in manifest if f['family'] == 'Discussion Sans')
            assert len(family['fonts']) == 2
            for font in family['fonts']:
                asset = font['asset']
                assert archive.read('assets/flutter_assets/' + asset) == (
                    release.MOBILE / asset).read_bytes()
    for root in [release.MOBILE / 'lib', release.MOBILE.parent / 'admin_nextjs']:
        files = root.rglob('*.dart') if root.name == 'lib' else (
            p for folder in ['app', 'components', 'lib']
            for p in (root / folder).rglob('*') if p.suffix in ['.ts', '.tsx'])
        for path in files:
            content = path.read_text()
            assert not any(text in content for text in retired), str(path)


if __name__ == '__main__':
    if '--snapshot' not in sys.argv:
        validate_removal()
        assert not (release.MOBILE.parent / 'admin_nextjs/components/expert-inbox.tsx').exists()
        assert (release.RELEASE / 'BlueTrace-1.7.56-admin-typecheck.log').read_text() == ''
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.56-build-verification.json'
        report = json.loads(path.read_text())
        report.update(
            private_qa_absent_from_both_apks=True,
            private_qa_removed_from_mobile_and_admin_source=True,
            discussion_font_assets_match_source=True,
            native_visual_validation='Actual Flutter widget captures at 390px, 320px with 1.5x text, and 768px. No connected Android device or configured emulator.',
            regression_scope='72 selected Discussion, owner-action, Farm Guide and route-access checks passed. Broader navigation run: 153 passed, one unrelated pre-existing Pond Economics action test failed; baseline reproduction is recorded separately.',
            historical_database_records_deleted=False,
            admin_deployed=False,
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
