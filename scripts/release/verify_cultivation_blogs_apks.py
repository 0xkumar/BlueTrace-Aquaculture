"""Verify the Cultivation Blogs release against the signed 1.8.16 release."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs
from verify_store_category_flow_apks import failures

VERSION, BUILD = '1.8.17', 326
STEM = f'BlueTrace-{VERSION}'
EXPECTED_CHANGED = sorted('apps/mobile_flutter/' + name for name in [
    'android/app/src/main/kotlin/com/aqualedger/aqualedger_mobile/MainActivity.kt',
    'assets/images/blog-white-spot.png', 'assets/images/blog-vibrio.png',
    'assets/images/blog-ehp.png', 'assets/licenses/cultivation-blog-images.txt',
    'lib/app/router.dart', 'lib/core/widgets/page_navigation.dart',
    'lib/features/blogs/cultivation_blog.dart',
    'lib/features/blogs/cultivation_blogs_screen.dart',
    'lib/features/farmer/compact_farmer_home.dart', 'pubspec.yaml',
])


def event_results():
    events = [json.loads(line) for line in (
        RELEASE / f'{STEM}-full-events.jsonl').read_text().splitlines() if line.strip()]
    assert events[-1]['type'] == 'done', 'Full suite did not finish'
    suites, tests = {}, {}
    groups = {name: dict(passed=0, skipped=0, failed=0)
              for name in ('full_suite', 'store_regression', 'blogs')}
    for event in events:
        if event['type'] == 'suite':
            suites[event['suite']['id']] = Path(event['suite']['path']).name
        elif event['type'] == 'testStart':
            tests[event['test']['id']] = event['test']
        elif event['type'] == 'testDone' and not event['hidden']:
            test = tests[event['testID']]
            name = suites[test['suiteID']]
            status = ('skipped' if event['skipped'] else
                      'passed' if event['result'] == 'success' else 'failed')
            groups['full_suite'][status] += 1
            if 'store' in name or name.startswith(('warehouse', 'inventory')):
                groups['store_regression'][status] += 1
            if name == 'cultivation_blogs_test.dart':
                groups['blogs'][status] += 1
    assert groups['store_regression']['failed'] == 0, groups
    assert groups['store_regression']['passed'] >= 625, groups
    assert groups['blogs'] == dict(passed=20, skipped=0, failed=0), groups
    return groups


def permissions(apk):
    return sorted(line for line in subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines()
        if line.startswith('uses-permission'))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    if args.snapshot:
        save(RELEASE / f'{STEM}-source-snapshot.json', inputs())
        save(RELEASE / f'{STEM}-test-source-snapshot.json', hashes((MOBILE / 'test').rglob('*')))
        save(RELEASE / f'{STEM}-database-source-snapshot.json', hashes((ROOT / 'supabase/migrations').glob('*.sql')))
        print('Recorded application, test and database inputs.')
        return

    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert inputs() == snapshot, 'App inputs changed after the build snapshot'
    assert hashes((MOBILE / 'test').rglob('*')) == json.loads(
        (RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert database == json.loads((RELEASE / 'BlueTrace-1.8.16-database-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.16-build-verification.json').read_text())
    changed = sorted(name for name in set(snapshot) | set(previous['source_sha256'])
                     if snapshot.get(name) != previous['source_sha256'].get(name))
    assert changed == EXPECTED_CHANGED, changed
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    blog_tests = passing_tests(RELEASE / f'{STEM}-blog-tests.log')
    assert blog_tests['passed'] == 20
    affected = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    assert affected['passed'] == 89
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    found = failures(full)
    baseline = previous['preexisting_failures_reproduced_on_before_change_code']
    assert set(found) <= set(baseline), f'New failures: {set(found) - set(baseline)}'
    groups = event_results()
    assert groups['full_suite']['failed'] == len(found)
    captures = list((ROOT / 'preview/cultivation-blogs-implemented-20261214').glob('*.png'))
    assert len(captures) >= 12
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    assert config['APP_ENV'] == 'production' and all(config.values())

    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-cultivation-blogs-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        old_meta = next(item for item in previous['apks'] if item['abi'] == abi)
        old_path = RELEASE / old_meta['file']
        old, old_compiled = inspect(old_path, abi)
        assert meta['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > old['version_code']
        assert meta['certificate_sha256'] == old['certificate_sha256'] == old_meta['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable'] and meta['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(old_path)
        assert compiled != old_compiled
        for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'):
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ('Cultivation Blogs', 'Farmers Stories', 'Community News',
                       'home-cultivation-blogs', 'blog-contents', 'shareArticle',
                       'warehouse-store-value', 'Select Category'):
            assert any(marker.encode(encoding) in compiled
                       for encoding in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for name in ('blog-white-spot.png', 'blog-vibrio.png', 'blog-ehp.png'):
                relative = f'assets/images/{name}'
                assert archive.read(f'assets/flutter_assets/{relative}') == (MOBILE / relative).read_bytes()
            dex = b''.join(archive.read(name) for name in archive.namelist()
                           if re.fullmatch(r'classes\d*\.dex', name))
            assert b'bluetrace/cultivation_blogs' in dex
            assert b'android.intent.action.SEND' in dex
        meta.update(certificate_matches_previous=True, update_version_increased=True,
                    production_configuration_matches_previous=True,
                    permissions_unchanged=True, offline_blog_assets_verified=True,
                    native_share_channel_packaged=True)
        apks.append(meta)

    assert inputs() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Cultivation Blogs above Moon Phase, compact filtered library and offline editorial articles.',
        'source_sha256': snapshot, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed,
        'flutter_analysis': 'No issues found', 'focused_blog_tests': blog_tests,
        'affected_home_moon_and_store_tests': affected,
        **groups,
        'preexisting_failures_reproduced_on_before_change_code': found,
        'baseline_report': 'BlueTrace-1.8.16-build-verification.json',
        'new_full_suite_failures': [],
        'visual_evidence': 'preview/cultivation-blogs-implemented-20261214',
        'native_flutter_capture_count': len(captures),
        'starter_article_count': 5,
        'categories_awaiting_authentic_posts': ['Community News', 'Farmers Stories'],
        'article_content_sources': ['WOAH', 'ICAR-CIBA', 'FAO', 'Fisheries and Oceans Canada'],
        'blog_images': 'Illustrative images recreated from the approved UI preview; provenance bundled.',
        'sharing': 'Full article text and source links via Android Sharesheet; copy fallback.',
        'additional_database_migration_required': False,
        'production_database_modified': False, 'runtime_dependencies_changed': False,
        'physical_device_installation_tested': False,
        'emulator_installation_tested': False,
        'native_sharesheet_tested_on_hardware': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    print(json.dumps({key: report[key] for key in (
        'version', 'focused_blog_tests', 'full_suite', 'store_regression',
        'new_full_suite_failures', 'apks')}, indent=2))


if __name__ == '__main__':
    main()
