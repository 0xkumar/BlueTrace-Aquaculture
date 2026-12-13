"""Verify the manual Feed bag weights against BlueTrace 1.7.48."""
from pathlib import Path
import json
import hashlib
import re
import sys
import zipfile
import verify_compact_expenses_apks as release

if __name__ == '__main__':
    release.VERSION = '1.7.49'
    release.BUILD = 258
    release.VARIANT = 'manual-feed-weight'
    release.PREVIOUS_VERSION = '1.7.48'
    release.PREVIOUS_VARIANT = 'store-repeat-purchase'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.49-source-snapshot.json'
    release.CHANGE = 'Enter Manually in the Feed bag-weight selector; validate, save, restore and reuse positive custom decimal bag weights with matching database rules.'
    release.VISUAL_DIRECTORY = 'preview/store-manual-feed-weight-implemented'
    release.IMPLEMENTATION_MARKERS = ('store-manual-bag-weight', 'Enter bag weight', 'Enter Manually', 'Add Existing Product')
    release.DATABASE_PREREQUISITE = 'Apply BlueTrace-1.7.49-database-update.sql once before saving custom Feed bag weights. Production database is unchanged by this build.'
    if '--snapshot' not in sys.argv:
        config = json.loads(release.DEFINES.read_text())
        key = config['SUPABASE_PUBLISHABLE_KEY'].encode()
        pattern = (rb'sb_publishable_[A-Za-z0-9_-]+' if key.startswith(b'sb_publishable_')
                   else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk') as archive:
                compiled = archive.read(f'lib/{abi}/libapp.so')
            assert key in set(re.findall(pattern, compiled)), 'Compiled public key differs from the exact production configuration'
        visual = (release.RELEASE / 'BlueTrace-1.7.49-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual
        database_tests = (release.RELEASE / 'BlueTrace-1.7.49-database-tests.log').read_text()
        assert 'PASS Manual Feed bag weights:' in database_tests
        assert (release.RELEASE / 'BlueTrace-1.7.49-database-update.sql').read_bytes() == (release.MOBILE.parent.parent / 'supabase/migrations/202611240001_store_manual_feed_bag_weight.sql').read_bytes()
    release.main()
    if '--snapshot' not in sys.argv:
        report_path = release.RELEASE / 'BlueTrace-1.7.49-build-verification.json'
        report = json.loads(report_path.read_text())
        report['additional_database_migration_required'] = True
        report['database_update_file'] = 'BlueTrace-1.7.49-database-update.sql'
        update = release.RELEASE / report['database_update_file']
        report['database_update_sha256'] = hashlib.sha256(update.read_bytes()).hexdigest()
        report['database_validation'] = 'Isolated local Postgres: custom decimals, exact stock and per-bag cost, retry safety, precision rejection, corrections and permissions; existing Store regressions also pass.'
        report_path.write_text(json.dumps(report, indent=2) + '\n')
        with (release.RELEASE / 'BlueTrace-1.7.49-SHA256SUMS.txt').open('a') as sums:
            sums.write(f"{report['database_update_sha256']}  {update.name}\n")
