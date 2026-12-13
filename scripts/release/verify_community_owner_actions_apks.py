"""Verify author controls in Ask Expert and their required database update."""
import hashlib
import json
import re
import sys
import zipfile

import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.54'
    release.BUILD = 263
    release.VARIANT = 'community-owner-actions'
    release.PREVIOUS_VERSION = '1.7.53'
    release.PREVIOUS_VARIANT = 'pond-refinements'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.54-source-snapshot.json'
    release.CHANGE = 'Discussion-only owner edits/deletions before a first response, direct reply threading and locks, self-report prevention, full-size action menus and mandatory server enforcement.'
    release.VISUAL_DIRECTORY = 'preview/community-owner-actions-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'community_edit_post', 'community_delete_own_post', 'Edit question',
        'Edit reply', 'Delete ', 'Question deleted.', 'Reply deleted.',
        'post-actions-',
        'You cannot report your own content.',
    )
    release.DATABASE_PREREQUISITE = 'Apply BlueTrace-1.7.54-database-update.sql in Supabase before installing the APK.'
    migration = release.MOBILE.parents[1] / 'supabase/migrations/202611250001_community_owner_actions.sql'
    update = release.RELEASE / 'BlueTrace-1.7.54-database-update.sql'
    if '--snapshot' not in sys.argv:
        assert update.read_text() == 'BEGIN;\n\n' + migration.read_text() + '\nCOMMIT;\n'
        config = json.loads(release.DEFINES.read_text())
        key = config['SUPABASE_PUBLISHABLE_KEY'].encode()
        pattern = (rb'sb_publishable_[A-Za-z0-9_-]+' if key.startswith(b'sb_publishable_')
                   else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk') as archive:
                assert key in set(re.findall(pattern, archive.read(f'lib/{abi}/libapp.so')))
        database = (release.RELEASE / 'BlueTrace-1.7.54-database-tests.log').read_text()
        assert 'PASS Community owner permissions' in database
        assert 'Community Q&A security checks passed.' in database
        assert all(f'PASS Concurrent author/reply scenario {number}:' in database for number in range(1, 5))
        assert '+1: All tests passed!' in (release.RELEASE / 'BlueTrace-1.7.54-visual-checks.log').read_text()
    release.main()
    if '--snapshot' not in sys.argv:
        report_path = release.RELEASE / 'BlueTrace-1.7.54-build-verification.json'
        report = json.loads(report_path.read_text())
        report.update(additional_database_migration_required=True,
                      database_update_file=update.name,
                      database_update_sha256=hashlib.sha256(update.read_bytes()).hexdigest(),
                      database_validation='Isolated PostgreSQL/PostGIS: repeated installation, legacy backfill, author authorization, stale revisions, retry safety, direct reply locks, original community regression and four simultaneous mutation/reply cases.',
                      regression_scope='59 selected app checks; all passed. Full suite not rerun; previously documented baseline failures are not claimed fixed.')
        report_path.write_text(json.dumps(report, indent=2) + '\n')
        with (release.RELEASE / 'BlueTrace-1.7.54-SHA256SUMS.txt').open('a') as checksums:
            checksums.write(f"{report['database_update_sha256']}  {update.name}\n")
