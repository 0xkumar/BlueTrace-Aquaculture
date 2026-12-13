"""Verify the selected solid teal Harvest Support update and its update APKs."""
import argparse
from datetime import datetime, timezone
import json
import shutil
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs

VERSION = '1.7.96'
BUILD = 305
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.7.96-before-solid-teal-harvest'
EVIDENCE = ROOT / 'preview/harvest-solid-teal-implemented'
APPROVED = ROOT / 'preview/harvest-solid-teal-original-tools-20261207/generated/home.dart'


def verify_scope():
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.95-source-snapshot.json').read_text())
    assert before == previous, 'Unexpected release baseline'
    current = inputs()
    changed = sorted(k for k in set(before) | set(current) if before.get(k) != current.get(k))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    old = (ROLLBACK / 'compact_farmer_home.dart').read_text()
    actual = (MOBILE / 'lib/features/farmer/compact_farmer_home.dart').read_text()
    first, last = 'class _CompactHarvestBanner extends', 'class _HomeSeedLink extends'
    assert old[:old.index(first)] == actual[:actual.index(first)]
    assert old[old.index(last):] == actual[actual.index(last):]
    approved = APPROVED.read_text()
    for original, package in {
        '../../app/theme.dart': 'app/theme.dart',
        '../../core/domain/farm_overview.dart': 'core/domain/farm_overview.dart',
        '../../core/models/models.dart': 'core/models/models.dart',
        '../../core/widgets/role_nav.dart': 'core/widgets/role_nav.dart',
    }.items():
        approved = approved.replace(f"'package:aqualedger_mobile/{package}'", f"'{original}'")
    for literal, token in [
        ('const Color(0xFF075E73)', 'AquaColors.brand'),
        ('const Color(0xFFFFFFFF)', 'Colors.white'),
        ('const Color(0xFFD8EEF2)', 'AquaColors.brandSoft'),
        ('Color(0xFFFFFFFF)', 'Colors.white'),
    ]:
        approved = approved.replace(literal, token)
    assert actual == approved, 'Production differs from the approved design'
    assert (MOBILE / 'pubspec.yaml').read_text() == (ROLLBACK / 'pubspec.yaml').read_text().replace(
        'version: 1.7.95+304', 'version: 1.7.96+305')
    return current, changed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', action='store_true')
    args = parser.parse_args()
    source, changed = verify_scope()
    tests = hashes((MOBILE / 'test').rglob('*'))
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert tests == json.loads((ROLLBACK / 'tests-before.json').read_text())
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    if args.snapshot:
        for label, data in [('source', source), ('test-source', tests), ('database-source', database)]:
            save(RELEASE / f'{STEM}-{label}-snapshot.json', data)
        print('Recorded release inputs. Only the banner colours and version differ from 1.7.95.')
        return

    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert database == json.loads((RELEASE / f'{STEM}-database-source-snapshot.json').read_text())
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    checks = passing_tests(RELEASE / f'{STEM}-home-tests.log')
    assert checks['passed'] == 28
    visual = json.loads((EVIDENCE / 'verification.json').read_text())
    assert len(visual['viewports']) == 6
    assert all(v['matches_current_geometry'] and v['complete_banner'] for v in visual['viewports'])
    assert (EVIDENCE / 'review.md').read_text().startswith('disposition: ship')
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    previous = json.loads((RELEASE / 'BlueTrace-1.7.95-build-verification.json').read_text())
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-solid-teal-harvest-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        prior = next(item for item in previous['apks'] if item['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace' and compiled != old_compiled
        assert all(config[key].encode() in compiled and config[key].encode() in old_compiled
                   for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        assert all(any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le'))
                   for marker in ('home-harvest-banner', 'Best harvest price', 'Explore support', 'home-tool-'))
        with zipfile.ZipFile(target) as archive:
            asset = 'assets/images/harvest-support-hero.webp'
            assert archive.read(f'assets/flutter_assets/{asset}') == (MOBILE / asset).read_bytes()
        result.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                      production_configuration_matches_previous=True, harvest_photo_matches_source=True)
        apks.append(result)
    assert inputs() == source, 'Source changed during verification'
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Approved solid teal Harvest Support background with white heading/action and pale teal supporting text.'],
        'farm_tools_unchanged': True, 'other_home_ui_unchanged': True,
        'matches_approved_design': True, 'changed_application_inputs': changed,
        'source_sha256': source, 'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.7.95-build-verification.json',
        'flutter_analysis': 'No issues found', 'home_and_visual_flutter_checks': checks,
        'visual_evidence': 'preview/harvest-solid-teal-implemented: native widget renders, not device screenshots.',
        'review': 'preview/harvest-solid-teal-implemented/review.md',
        'broader_affected_suite_repeated': False, 'full_suite_repeated': False,
        'test_source_unchanged': True, 'new_database_migration_required': False,
        'production_database_modified': False, 'installed_on_device': False,
        'ios_build_verified': False, 'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Solid teal Harvest Support\n\n'
        'Install arm64-v8a over the existing app on a 64-bit Android phone.\n'
        'Use armeabi-v7a for an older 32-bit phone. Do not uninstall first.\n'
        'Package and signing certificate match 1.7.95; ABI version codes increase to 2305/1305.\n'
        'Existing live configuration is retained. No database update is required.\n\n'
        'Only the Harvest Support banner colours change. Farm Tools and all other home UI remain unchanged.\n'
        'The production screen matches the approved design pixel-for-pixel at the three tested phone sizes.\n'
        '27 existing home tests and one native capture comparison pass; static analysis found no issues.\n'
        'Broader/full suites were not repeated for this colour-only update.\n'
        'Visual evidence is native Flutter widgets, not device/emulator screenshots. Device installation was not tested.\n'
    )
    print(json.dumps({'version': VERSION, 'checks': checks, 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
