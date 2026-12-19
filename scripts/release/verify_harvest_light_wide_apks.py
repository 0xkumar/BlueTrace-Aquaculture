"""Verify the lighter Harvest Support banner and signed update APKs."""

from datetime import datetime, timezone
import json
import shutil
import zipfile

from verify_approved_pond_changes_apks import hashes, passing_tests, save
from verify_cultivation_blogs_apks import permissions
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs

VERSION, BUILD = '1.8.18', 327
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.18-before-harvest-light-wide'
EVIDENCE = ROOT / 'preview/harvest-light-wide-implemented-20261214'


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.8.17-build-verification.json').read_text())
    changed = sorted(key for key in set(source) | set(previous['source_sha256'])
                     if source.get(key) != previous['source_sha256'].get(key))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    old = (ROLLBACK / 'compact_farmer_home.dart').read_text()
    actual = (MOBILE / 'lib/features/farmer/compact_farmer_home.dart').read_text()
    marker = 'class _CompactHarvestBanner extends StatelessWidget'
    assert old[:old.index(marker)] == actual[:actual.index(marker)]
    height_marker = '    return '
    old_banner = old[old.index(marker):]
    new_banner = actual[actual.index(marker):]
    assert old_banner[:old_banner.index(height_marker)] == new_banner[:new_banner.index(height_marker)]
    assert 'color: const Color(0xFFEAF5F5)' in new_banner
    assert 'color: const Color(0xFF42616A)' in new_banner
    assert 'constraints.maxWidth * .44' in new_banner
    assert 'height: height,' in new_banner
    assert (MOBILE / 'pubspec.yaml').read_text() == (
        ROLLBACK / 'pubspec.yaml').read_text().replace(
            'version: 1.8.17+326', 'version: 1.8.18+327')

    for label, current in [
        ('tests', hashes((MOBILE / 'test').rglob('*'))),
        ('database', hashes((ROOT / 'supabase/migrations').glob('*.sql'))),
    ]:
        assert current == json.loads((ROLLBACK / f'{label}.json').read_text())
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    affected = passing_tests(RELEASE / f'{STEM}-affected-tests.log')
    geometry_checks = passing_tests(RELEASE / f'{STEM}-geometry.log')
    scale_checks = passing_tests(RELEASE / f'{STEM}-scale-boundary.log')
    assert affected['passed'] == 81
    assert geometry_checks['passed'] == 9
    assert scale_checks['passed'] == 12
    before = {row['id']: row for row in map(json.loads, (
        EVIDENCE / 'before-geometry.jsonl').read_text().splitlines())}
    after = {row['id']: row for row in map(json.loads, (
        EVIDENCE / 'after-geometry.jsonl').read_text().splitlines())}
    assert set(before) == set(after) and len(after) == 9
    for key, row in after.items():
        assert abs(row['height'] - before[key]['height']) < .01, key
        assert row['width'] == before[key]['width'], key
        if key.endswith('-1.0'):
            assert row['photo_width'] > before[key]['photo_width'], key
        else:
            assert row['photo_width'] == before[key]['photo_width'], key
    captures = sorted(EVIDENCE.glob('*.png'))
    assert len(captures) >= 9
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert set(config) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    assert config['APP_ENV'] == 'production' and all(config.values())

    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-harvest-banner-live-{abi}.apk'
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
        for marker in ('Best harvest price', 'Explore support', 'home-harvest-banner',
                       'Cultivation Blogs', 'Moon Phase', 'Select Category'):
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for asset in ('harvest-support-hero.webp', 'blog-white-spot.png',
                          'blog-vibrio.png', 'blog-ehp.png'):
                name = f'assets/images/{asset}'
                assert archive.read(f'assets/flutter_assets/{name}') == (MOBILE / name).read_bytes()
        meta.update(certificate_matches_previous=True, update_version_increased=True,
                    permissions_unchanged=True, production_configuration_matches_previous=True,
                    original_harvest_and_blog_assets_verified=True)
        apks.append(meta)

    assert inputs() == source, 'Application inputs changed during build/verification'
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Pale aqua Harvest Support banner with wider right photo; original banner height retained.',
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'previous_release': 'BlueTrace-1.8.17-build-verification.json',
        'flutter_analysis': 'No issues found', 'affected_checks': affected,
        'original_height_comparisons': geometry_checks, 'text_scale_boundary_checks': scale_checks,
        'all_nine_viewport_heights_unchanged': True,
        'normal_text_photo_wider_at_all_six_sizes': True,
        'enlarged_text_preserves_original_photo_width': True,
        'visual_evidence': str(EVIDENCE.relative_to(ROOT)),
        'native_flutter_capture_count': len(captures),
        'full_suite_repeated': False,
        'previous_full_suite_known_failures': len(previous['preexisting_failures_reproduced_on_before_change_code']),
        'database_and_test_sources_unchanged': True,
        'runtime_dependencies_changed': False, 'new_database_migration_required': False,
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Harvest Support banner\n\n'
        'Lighter pale aqua background and a wider photo on the right.\n'
        'Original banner height, copy, tap destination and photo retained.\n'
        'Normal text uses up to 44% image width, with space reserved for text on narrow phones.\n'
        'Enlarged text retains its previous photo width and wrapping.\n\n'
        '81 affected checks and 21 original-height comparisons pass; static analysis clean.\n'
        'Full suite not repeated for this isolated visual change.\n'
        'The preceding release recorded 21 preexisting full-suite failures.\n'
        'APK archive, signatures, package, higher version codes and live configuration verified.\n'
        'Device/emulator installation was not tested. No device was connected.\n'
        'No database update required. Install over the existing app; do not uninstall first.\n'
    )
    print(json.dumps({key: report[key] for key in (
        'version', 'affected_checks', 'original_height_comparisons',
        'text_scale_boundary_checks', 'apks')}, indent=2))


if __name__ == '__main__':
    main()
