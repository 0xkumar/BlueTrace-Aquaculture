"""Verify the spacing-only Moon Phase height reduction and update APKs."""

from datetime import datetime, timezone
import json
import shutil
import struct
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_cultivation_blogs_apks import permissions
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.19', 328
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.19-before-moon-height'
EVIDENCE = ROOT / 'preview/moon-height-reduced-20261214'


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.18-build-verification.json').read_text())
    changed = sorted(key for key in set(source) | set(previous['source_sha256'])
                     if source.get(key) != previous['source_sha256'].get(key))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/moon_phase_section.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    expected = (ROLLBACK / 'moon_phase_section.dart').read_text()
    for old, new in [
        ('EdgeInsets.fromLTRB(16, 17, 16, 14)', 'EdgeInsets.fromLTRB(16, 12, 16, 10)'),
        ('const SizedBox(height: 18)', 'const SizedBox(height: 12)'),
        ('const SizedBox(height: 14)', 'const SizedBox(height: 10)'),
        ('const SizedBox(height: 11)', 'const SizedBox(height: 8)'),
    ]:
        assert expected.count(old) == 1
        expected = expected.replace(old, new)
    assert (MOBILE / 'lib/features/farmer/moon_phase_section.dart').read_text() == expected
    assert (MOBILE / 'pubspec.yaml').read_text() == (
        ROLLBACK / 'pubspec.yaml').read_text().replace(
            'version: 1.8.18+327', 'version: 1.8.19+328')
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    old_tests = json.loads((ROLLBACK / 'tests.json').read_text())
    assert sorted(key for key in set(tests) | set(old_tests)
                  if tests.get(key) != old_tests.get(key)) == [
                      'apps/mobile_flutter/test/moon_phase_section_test.dart']
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((ROLLBACK / 'database.json').read_text())
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    affected = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    height_checks = passing_tests(RELEASE / f'{STEM}-height-comparison.log')
    assert affected['passed'] == 81 and height_checks['passed'] == 5
    visual_dimensions = []
    for path in sorted((EVIDENCE / 'baselines').glob('*.png')):
        old_path = ROOT / 'preview/pearl-line-warning-near-moon-20261211' / path.name
        old_size = struct.unpack('>II', old_path.read_bytes()[16:24])
        new_size = struct.unpack('>II', path.read_bytes()[16:24])
        assert old_size[0] == new_size[0] and old_size[1] - new_size[1] == 44
        visual_dimensions.append(dict(name=path.name, before=old_size, after=new_size))
    assert len(visual_dimensions) == 5
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    assert config['APP_ENV'] == 'production' and all(config.values())

    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-moon-height-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        meta, compiled = inspect(target, abi)
        prior_meta = next(row for row in previous['apks'] if row['abi'] == abi)
        prior_path = RELEASE / prior_meta['file']
        prior, prior_compiled = inspect(prior_path, abi)
        assert meta['package'] == prior['package'] == 'com.aqualedger.aqualedger_mobile'
        assert meta['version_name'] == VERSION
        assert meta['version_code'] == BUILD + offset > prior['version_code']
        assert meta['certificate_sha256'] == prior['certificate_sha256'] == prior_meta['certificate_sha256']
        assert meta['signature_v2_verified'] and meta['not_debuggable']
        assert meta['app_label'] == 'BlueTrace' and compiled != prior_compiled
        assert permissions(target) == permissions(prior_path)
        for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'):
            assert config[key].encode() in compiled and config[key].encode() in prior_compiled
        for marker in ('Moon Phase', 'moon-event-countdown', 'moon-tithi-',
                       'Best harvest price', 'Explore support', 'Cultivation Blogs'):
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for asset in ('moon-albedo-nasa.jpg', 'harvest-support-hero.webp',
                          'blog-white-spot.png', 'blog-vibrio.png', 'blog-ehp.png'):
                name = f'assets/images/{asset}'
                assert archive.read(f'assets/flutter_assets/{name}') == (MOBILE / name).read_bytes()
        meta.update(certificate_matches_previous=True, update_version_increased=True,
                    permissions_unchanged=True, production_configuration_matches_previous=True,
                    moon_harvest_and_blog_assets_verified=True)
        apks.append(meta)

    assert inputs() == source, 'Application inputs changed during build/verification'
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Moon Phase card is 22 logical pixels shorter through vertical spacing only.',
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.8.18-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_checks': affected,
        'native_height_comparisons': height_checks, 'visual_dimensions_at_2x': visual_dimensions,
        'visual_evidence': str(EVIDENCE.relative_to(ROOT)),
        'calendar_logic_and_content_unchanged': True,
        'text_and_moon_image_sizes_unchanged': True,
        'harvest_banner_unchanged_from_1_8_18': True,
        'visual_test_baselines_updated_for_intended_height_change': True,
        'full_suite_repeated': False,
        'previous_full_suite_known_failures': previous['previous_full_suite_known_failures'],
        'database_sources_unchanged': True, 'runtime_dependencies_changed': False,
        'new_database_migration_required': False,
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Shorter Moon Phase card\n\n'
        'Moon Phase height reduced by 22 logical pixels by tightening vertical spacing.\n'
        'Current tithi, day rail, reminder, countdown, text sizes and moon image are retained.\n'
        'Includes the lighter Harvest Support banner and wider photo from 1.8.18.\n\n'
        '81 affected checks and five before/after native height comparisons pass.\n'
        'Visual baselines reflect the intended height change; static analysis clean.\n'
        'Full suite not repeated for this spacing-only change. Previous full-suite known failures: 21.\n'
        'APK archive, signatures, package, higher version codes and live configuration verified.\n'
        'Device/emulator installation was not tested.\n'
        'No database update required. Install over the existing app; do not uninstall first.\n'
    )
    print(json.dumps({key: report[key] for key in (
        'version', 'affected_checks', 'native_height_comparisons', 'apks')}, indent=2))


if __name__ == '__main__':
    main()
