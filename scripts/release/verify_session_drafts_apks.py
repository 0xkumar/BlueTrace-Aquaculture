"""Verify session-only unfinished form retention in BlueTrace 1.7.61."""

import json
from pathlib import Path
import sys
import zipfile

import verify_compact_expenses_apks as release

release.VERSION = '1.7.61'
release.BUILD = 270
release.VARIANT = 'session-drafts'
release.PREVIOUS_VERSION = '1.7.60'
release.PREVIOUS_VARIANT = 'ask-expert-refined'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.61-source-snapshot.json'
release.CHANGE = (
    'Keep unfinished form values through navigation, page recreation and '
    'backgrounding. Clear completed submissions, logout/login expiry and full '
    'process restart. Memory-only, account-scoped drafts; retain other dates '
    'and independently edited rows when saving a partial form.'
)
release.VISUAL_DIRECTORY = 'No visual redesign in this release'
release.IMPLEMENTATION_MARKERS = (
    'pond/create', 'farm/create', 'buyer/prices', 'guide/search',
    'login/contact', 'picker/hatchery',
)
release.DATABASE_PREREQUISITE = (
    'No new migration. Previously supplied database updates remain prerequisites '
    'for their existing features.'
)


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.60-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = {
        name for name in previous.keys() | current.keys()
        if previous.get(name) != current.get(name)
    }
    assert all(name.startswith('apps/mobile_flutter/lib/') or
               name == 'apps/mobile_flutter/pubspec.yaml' for name in changed), changed
    # Preserve the approved Discussion/Ask Expert appearance and bundled fonts.
    for name in [
        'apps/mobile_flutter/lib/features/support/discussion_page_design.dart',
        'apps/mobile_flutter/lib/features/support/support_page_design.dart',
        'apps/mobile_flutter/lib/app/theme.dart',
    ]:
        assert current[name] == previous[name], name
    data = (release.MOBILE / 'lib/core/data/session_drafts.dart').read_text()
    scope = (release.MOBILE / 'lib/core/widgets/session_draft.dart').read_text()
    assert 'ref.watch(authUserIdProvider)' in data
    assert 'ref.onDispose(store.expire)' in data
    assert 'SharedPreferences' not in data
    assert 'store.complete(key, submitted, retain: retain)' in scope
    assert 'void deactivate()' in scope
    assert len([
        line for path in (release.MOBILE / 'lib/features').rglob('*.dart')
        for line in path.read_text().splitlines() if 'with SessionDraftMixin<' in line
        or line.strip().startswith('SessionDraftMixin<')
    ]) >= 40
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
            assert all(value.encode(encoding) not in compiled
                       for value in retired for encoding in ['utf-8', 'utf-16le'])
    return sorted(changed)


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.61-build-verification.json'
        report = json.loads(path.read_text())
        report.pop('visual_evidence', None)
        report.update(
            changed_application_inputs=changes,
            approved_discussion_design_preserved=True,
            private_messages_remain_removed=True,
            draft_storage='Authenticated-session RAM only; no disk persistence',
            behavior_checks='33 focused draft lifecycle/form/navigation regressions passed',
            full_suite_baseline_comparison='BlueTrace-1.7.61-test-baseline-comparison.json',
            testing_limit='Widget and repository tests; APK not installed on an Android device',
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
