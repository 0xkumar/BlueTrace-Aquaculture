"""Verify the requested farmer home shortcuts, Store tab and notification bell update."""
import argparse
from datetime import datetime, timezone
import json
import re
import shutil
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.7.97', 306
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.7.97-before-home-navigation'
EVIDENCE = ROOT / 'preview/home-navigation-implemented-20261207'


def scope():
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    assert before == json.loads((RELEASE / 'BlueTrace-1.7.96-source-snapshot.json').read_text())
    current = inputs()
    changed = sorted(k for k in set(before) | set(current) if before.get(k) != current.get(k))
    assert changed == sorted('apps/mobile_flutter/' + p for p in [
        'lib/app/router.dart', 'lib/core/widgets/role_nav.dart',
        'lib/features/farmer/compact_farmer_home.dart',
        'lib/features/farmer/farmer_home_destinations.dart',
        'lib/features/farmer/inventory_design.dart',
        'lib/features/farmer/inventory_screen.dart',
        'lib/features/support/expert_screens.dart', 'pubspec.yaml',
    ]), changed
    home = MOBILE / 'lib/features/farmer/compact_farmer_home.dart'
    old = (ROLLBACK / home.relative_to(ROOT)).read_text()
    new = home.read_text()
    first, last = 'class _CompactOverview extends', 'class _HomeTools extends'
    assert old[old.index(first):old.index(last)] == new[new.index(first):new.index(last)]
    banner = 'class _CompactHarvestBanner extends'
    assert old[old.index(banner):old.index('class _HomeSeedLink extends')].strip() == new[new.index(banner):].strip()
    for label in ['Ponds', 'Farm Guide', 'Reports', 'Today prices', 'Calculator', 'Pond History', 'News', 'Hatcheries']:
        assert f"('{label}'," in new
    assert '_HomeSeedLink' not in new and 'Hatcheries & seed' not in new
    assert 'home-notifications' in new and 'Icons.notifications_none_rounded' in new
    nav = MOBILE / 'lib/core/widgets/role_nav.dart'
    old_nav = (ROLLBACK / nav.relative_to(ROOT)).read_text()
    assert old_nav.split('_ => const [')[0] == nav.read_text().split('_ => const [')[0]
    assert (MOBILE / 'pubspec.yaml').read_text() == (ROLLBACK / 'apps/mobile_flutter/pubspec.yaml').read_text().replace(
        'version: 1.7.96+305', 'version: 1.7.97+306')
    return current, changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    source, changed = scope()
    tests = hashes((MOBILE / 'test').rglob('*'))
    before_tests = json.loads((ROLLBACK / 'tests-before.json').read_text())
    changed_tests = sorted(k for k in set(tests) | set(before_tests) if tests.get(k) != before_tests.get(k))
    assert changed_tests == sorted('apps/mobile_flutter/test/' + p for p in [
        'compact_farmer_home_test.dart', 'new_pond_empty_state_test.dart', 'home_navigation_update_test.dart'])
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    if args.snapshot:
        for label, value in [('source', source), ('test-source', tests), ('database-source', database)]:
            save(RELEASE / f'{STEM}-{label}-snapshot.json', value)
        print('Recorded application, test and unchanged database inputs before build.')
        return
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-home-tests.log')
    assert checks['passed'] == 34
    affected = (RELEASE / f'{STEM}-affected-tests.log').read_text()
    failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', affected)))
    baseline = json.loads((RELEASE / 'BlueTrace-1.7.95-build-verification.json').read_text())
    assert set(failures) <= set(baseline['preexisting_failures_documented_in_1_7_93'])
    counts = re.search(r'\+(\d+)(?:\s+~(\d+))?(?:\s+-(\d+))?: (?:Some tests failed[!.]|All tests passed!)', affected)
    assert counts and int(counts[3] or 0) == len(failures)
    assert (EVIDENCE / 'review.md').read_text().startswith('disposition: ship')
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    previous = json.loads((RELEASE / 'BlueTrace-1.7.96-build-verification.json').read_text())
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-home-navigation-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        item, compiled = inspect(target, abi)
        prior = next(p for p in previous['apks'] if p['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert item['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert item['version_name'] == VERSION
        assert item['version_code'] == BUILD + offset > old['version_code']
        assert item['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert item['signature_v2_verified'] and item['not_debuggable'] and item['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(configuration[k].encode() in compiled and configuration[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        for marker in ['home-notifications', '/farmer/notifications', '/farmer/news', '/farmer/hatcheries', 'Best harvest price']:
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le'))
        with zipfile.ZipFile(target) as archive:
            image = 'assets/images/harvest-support-hero.webp'
            assert archive.read(f'assets/flutter_assets/{image}') == (MOBILE / image).read_bytes()
        item.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True, harvest_photo_matches_source=True)
        apks.append(item)
    assert inputs() == source
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Hatcheries replaces PL purchases; lower Hatcheries & seed link removed.',
                    'News replaces Pond insights in Farm Tools.',
                    'Store moves to bottom navigation; Farm Guide moves to Farm Tools.',
                    'Small notification bell replaces the home avatar, keeping a 48dp target.'],
        'hatcheries_content_implemented': False, 'news_and_notifications': 'Coming-soon placeholders; no service or fabricated content.',
        'farm_metrics_and_harvest_banner_unchanged': True, 'buyer_and_hatchery_navigation_unchanged': True,
        'source_sha256': source, 'changed_application_inputs': changed, 'changed_test_inputs': changed_tests,
        'source_unchanged_during_build': True, 'previous_release': 'BlueTrace-1.7.96-build-verification.json',
        'flutter_analysis': 'No issues found', 'home_and_routing_checks': checks,
        'affected_suite_passed': int(counts[1]), 'affected_suite_skipped': int(counts[2] or 0),
        'preexisting_failures': failures, 'new_affected_suite_failures': [], 'full_suite_repeated': False,
        'visual_evidence': 'preview/home-navigation-implemented-20261207: actual native widget renders, not device screenshots.',
        'review': 'preview/home-navigation-implemented-20261207/review.md',
        'new_database_migration_required': False, 'production_database_modified': False,
        'installed_on_device': False, 'ios_build_verified': False, 'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{p['sha256']}  {p['file']}\n" for p in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Home tools and navigation\n\n'
        'Install arm64-v8a over the existing app on a 64-bit Android phone.\n'
        'Use armeabi-v7a for older 32-bit phones. Do not uninstall first.\n'
        'Package/certificate/live configuration match 1.7.96; version codes increase to 2306/1306.\n'
        'No database update required.\n\n' + '\n'.join(report['changes']) + '\n\n'
        'Hatcheries is deliberately blank. News and Notifications are coming-soon placeholders.\n'
        '34 home/routing tests pass; static analysis is clean. Broader affected checks: '
        f'{int(counts[1])} pass, {len(failures)} documented pre-existing failure(s), no new failures.\n'
        'Visual evidence is native Flutter widgets; physical-device installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'checks': checks, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
