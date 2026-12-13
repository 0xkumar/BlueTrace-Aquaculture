"""Verify the Compact Home contact footer APKs and update compatibility."""

from datetime import datetime, timezone
import json
import re
import shutil
import subprocess
import struct
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs
from verify_approved_pond_changes_apks import hashes

VERSION, BUILD = '1.8.2', 311
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.2-before-contact-footer'


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def has_glyph(font, point):
    """Read the subset font cmap without an additional font dependency."""
    for i in range(struct.unpack_from('>H', font, 4)[0]):
        tag, _, base, _ = struct.unpack_from('>4sIII', font, 12 + 16 * i)
        if tag != b'cmap':
            continue
        for j in range(struct.unpack_from('>H', font, base + 2)[0]):
            _, _, relative = struct.unpack_from('>HHI', font, base + 4 + 8 * j)
            start = base + relative
            kind = struct.unpack_from('>H', font, start)[0]
            if kind == 12:
                for k in range(struct.unpack_from('>I', font, start + 12)[0]):
                    first, last, glyph = struct.unpack_from('>III', font, start + 16 + 12 * k)
                    if first <= point <= last and glyph + point - first != 0:
                        return True
            elif kind == 4 and point <= 0xffff:
                count = struct.unpack_from('>H', font, start + 6)[0] // 2
                for k in range(count):
                    last = struct.unpack_from('>H', font, start + 14 + 2 * k)[0]
                    first = struct.unpack_from('>H', font, start + 16 + 2 * count + 2 * k)[0]
                    if first <= point <= last:
                        delta = struct.unpack_from('>h', font, start + 16 + 4 * count + 2 * k)[0]
                        at = start + 16 + 6 * count + 2 * k
                        offset = struct.unpack_from('>H', font, at)[0]
                        if offset == 0:
                            return ((point + delta) & 0xffff) != 0
                        glyph = struct.unpack_from('>H', font, at + offset + 2 * (point - first))[0]
                        return glyph != 0 and ((glyph + delta) & 0xffff) != 0
    return False


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    changed = sorted(k for k in set(source) | set(before) if source.get(k) != before.get(k))
    assert changed == sorted('apps/mobile_flutter/' + p for p in [
        'assets/fonts/BlueTrace-Contact-Brands.ttf',
        'assets/fonts/CONTACT-BRANDS-LICENSE.txt',
        'lib/features/farmer/compact_farmer_home.dart',
        'lib/features/farmer/home_contact_footer.dart', 'pubspec.yaml',
    ]), changed
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    old_tests = json.loads((ROLLBACK / 'tests-before.json').read_text())
    changed_tests = sorted(k for k in set(tests) | set(old_tests) if tests.get(k) != old_tests.get(k))
    assert changed_tests == sorted('apps/mobile_flutter/test/' + p for p in [
        'home_contact_footer_test.dart'])
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    assert (MOBILE / 'pubspec.lock').read_bytes() == (ROLLBACK / 'apps/mobile_flutter/pubspec.lock').read_bytes()
    log = (RELEASE / f'{STEM}-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', log)
    assert match and int(match[1]) == 113 and '[E]' not in log
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    previous = json.loads((RELEASE / 'BlueTrace-1.8.1-build-verification.json').read_text())
    assets = ['assets/fonts/CONTACT-BRANDS-LICENSE.txt', 'assets/fonts/NotoSansTelugu-Bold.ttf', 'assets/fonts/NOTO-LICENSE.txt',
              'assets/images/moon-albedo-nasa.jpg', 'assets/licenses/astronomia-LICENSE.txt',
              'assets/licenses/lunar-sources.txt', 'assets/images/harvest-support-hero.webp']
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-compact-contact-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        prior = next(p for p in previous['apks'] if p['abi'] == abi)
        old, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256'] == prior['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable'] and result['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(configuration[k].encode() in compiled and configuration[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        for marker in ['Moon Phase', 'Contact Us', 'Made with', 'Blue Trace',
                       'home-contact-footer', 'home-contact-', 'Instagram', 'WhatsApp',
                       'https://www.instagram.com/bluetrace_harvest/',
                       'bluetrace.support@gmail.com', '+919912744675', 'wa.me', 'mailto']:
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for asset in assets:
                assert archive.read('assets/flutter_assets/' + asset) == (MOBILE / asset).read_bytes()
            manifest = json.loads(archive.read('assets/flutter_assets/FontManifest.json'))
            telugu = next(f for f in manifest if f['family'] == 'Noto Sans Telugu')
            assert telugu['fonts'] == [{'asset': 'assets/fonts/NotoSansTelugu-Bold.ttf', 'weight': 700}]
            brands = next(f for f in manifest if f['family'] == 'Blue Trace Brands')
            assert brands['fonts'] == [{'asset': 'assets/fonts/BlueTrace-Contact-Brands.ttf'}]
            brand_font = archive.read('assets/flutter_assets/assets/fonts/BlueTrace-Contact-Brands.ttf')
            assert all(has_glyph(brand_font, cp) for cp in (0xf16d, 0xf232)), 'Contact icon glyph missing from APK'

        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        old_permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(RELEASE / prior['file'])], text=True)
        # The package line includes the version, while permission declarations must match.
        assert sorted(p for p in permissions.splitlines() if p.startswith('uses-permission')) == sorted(
            p for p in old_permissions.splitlines() if p.startswith('uses-permission'))
        result.update(certificate_matches_previous=True, update_version_increased=True,
                      production_configuration_matches_previous=True, assets_match_source=True,
                      telugu_font_manifest_verified=True, contact_brand_glyphs_verified=True, permissions_unchanged=True)
        apks.append(result)
    assert inputs() == source
    save(RELEASE / f'{STEM}-database-source-snapshot.json', database)
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Approved Compact Line footer below Moon Phase at the bottom of farmer Home.',
                    'Instagram gradient, Gmail multicolour envelope and WhatsApp green; Made with love Blue Trace signature.',
                    'Contact actions open the user-provided Instagram, email and WhatsApp destinations externally; unavailable apps offer Copy.'],
        'contact_destinations': {
            'instagram': 'https://www.instagram.com/bluetrace_harvest/',
            'email': 'mailto:bluetrace.support@gmail.com',
            'whatsapp': 'https://wa.me/919912744675',
        },
        'source_sha256': source, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed, 'changed_test_inputs': changed_tests,
        'focused_tests_passed': int(match[1]), 'analysis': 'No issues found',
        'moon_section_unchanged': True, 'database_unchanged': True, 'dependencies_unchanged': True,
        'permissions_unchanged': True,
        'visual_evidence': 'preview/contact-footer-implemented-20261211: actual Flutter widget renders.',
        'approved_design': 'preview/contact-footer-original-colours-20261211',
        'approved_footer_exact_pixel_checks': 3,
        'existing_moon_exact_pixel_checks': 5,
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'android_capture_status': 'No connected device; prior official emulator system-image downloads failed.',
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{a['sha256']}  {a['file']}\n" for a in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - approved Compact Home contact footer\n\n'
        'Install arm64-v8a on most Android phones; armeabi-v7a is the older 32-bit alternative.\n'
        'Install over the existing app without uninstalling. Package, signing certificate and live backend match 1.8.1.\n'
        'No database update, new permission or dependency change.\n\n' + '\n'.join(report['changes']) + '\n\n'
        '113 focused tests passed, including three exact footer comparisons, five retained Moon comparisons and all three public contact actions; static analysis clean. Signatures, version codes, font, assets and live configuration verified.\n'
        'Device/emulator installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': int(match[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
