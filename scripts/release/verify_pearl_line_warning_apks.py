"""Verify the approved raised-warning Pearl Line APKs and update compatibility."""

from datetime import datetime, timezone
import json
import re
import shutil
import subprocess
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect
from verify_pond_location_pin_apks import inputs
from verify_approved_pond_changes_apks import hashes

VERSION, BUILD = '1.8.1', 310
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.1-before-raised-moon-warning'


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def main():
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    changed = sorted(k for k in set(source) | set(before) if source.get(k) != before.get(k))
    assert changed == sorted('apps/mobile_flutter/' + p for p in [
        'lib/features/farmer/moon_phase_section.dart', 'pubspec.yaml',
    ]), changed
    tests = hashes((MOBILE / 'test').rglob('*'))
    assert tests == json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    old_tests = json.loads((ROLLBACK / 'tests-before.json').read_text())
    changed_tests = sorted(k for k in set(tests) | set(old_tests) if tests.get(k) != old_tests.get(k))
    assert changed_tests == sorted('apps/mobile_flutter/test/' + p for p in [
        'moon_phase_section_test.dart'])
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    assert (MOBILE / 'pubspec.lock').read_bytes() == (ROLLBACK / 'apps/mobile_flutter/pubspec.lock').read_bytes()
    log = (RELEASE / f'{STEM}-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', log)
    assert match and int(match[1]) == 104 and '[E]' not in log
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    previous = json.loads((RELEASE / 'BlueTrace-1.8.0-build-verification.json').read_text())
    assets = ['assets/fonts/NotoSansTelugu-Bold.ttf', 'assets/fonts/NOTO-LICENSE.txt',
              'assets/images/moon-albedo-nasa.jpg', 'assets/licenses/astronomia-LICENSE.txt',
              'assets/licenses/lunar-sources.txt', 'assets/images/harvest-support-hero.webp']
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pearl-line-warning-live-{abi}.apk'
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
        for marker in ['Moon Phase', 'moon-telugu-tithi', 'moon-moulting-reminder',
                       "It's Moulting Time, Take proper care", 'moon-moulting-date', 'moon-today-date', 'moon-care-warning',
                       'అమావాస్య', 'పౌర్ణమి', 'అష్టమి', 'నవమి', 'Yesterday']:
            assert any(marker.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for asset in assets:
                assert archive.read('assets/flutter_assets/' + asset) == (MOBILE / asset).read_bytes()
            manifest = json.loads(archive.read('assets/flutter_assets/FontManifest.json'))
            telugu = next(f for f in manifest if f['family'] == 'Noto Sans Telugu')
            assert telugu['fonts'] == [{'asset': 'assets/fonts/NotoSansTelugu-Bold.ttf', 'weight': 700}]
        permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(target)], text=True)
        old_permissions = subprocess.check_output([str(SDK / 'aapt2'), 'dump', 'permissions', str(RELEASE / prior['file'])], text=True)
        # The package line includes the version, while permission declarations must match.
        assert sorted(p for p in permissions.splitlines() if p.startswith('uses-permission')) == sorted(
            p for p in old_permissions.splitlines() if p.startswith('uses-permission'))
        result.update(certificate_matches_previous=True, update_version_increased=True,
                      production_configuration_matches_previous=True, assets_match_source=True,
                      telugu_font_manifest_verified=True, permissions_unchanged=True)
        apks.append(result)
    assert inputs() == source
    save(RELEASE / f'{STEM}-database-source-snapshot.json', database)
    report = {
        'version': VERSION, 'build_number': BUILD, 'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': ['Approved Pearl Line refinement: date above Telugu tithi, small raised warning and tiny text moved closer to the moon.',
                    'Yesterday, Today and Tomorrow now display Telugu tithi names.',
                    "It's Moulting Time, Take proper care",
                    'Next care-calendar event among Ashtami/Navami in both pakshas and full/new moon, named in Telugu.',
                    'Dates and day countdown use the device local calendar; events advance after their actual instant.'],
        'source_sha256': source, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed, 'changed_test_inputs': changed_tests,
        'focused_tests_passed': int(match[1]), 'analysis': 'No issues found',
        'home_unchanged': True, 'database_unchanged': True, 'dependencies_unchanged': True,
        'permissions_unchanged': True,
        'readings': 'Current local clock time; not a sunrise-based regional panchang.',
        'reminder_copy': 'Provided by the user; lunar dates do not diagnose an individual pond.',
        'visual_evidence': 'preview/pearl-line-warning-implemented-20261211: actual Flutter widget renders.',
        'approved_design': 'preview/pearl-line-warning-near-moon-20261211',
        'approved_design_exact_pixel_checks': 5,
        'moulting_date_method': 'Earliest future 0/84/96/180/264/276-degree Sun-Moon elongation; local civil-date countdown.',
        'physical_device_installation_tested': False, 'emulator_installation_tested': False,
        'android_capture_status': 'No connected device; prior official emulator system-image downloads failed.',
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{a['sha256']}  {a['file']}\n" for a in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - approved Pearl Line date and warning refinement\n\n'
        'Install arm64-v8a on most Android phones; armeabi-v7a is the older 32-bit alternative.\n'
        'Install over the existing app without uninstalling. Package, signing certificate and live backend match 1.8.0.\n'
        'No database update, new permission or dependency change.\n\n' + '\n'.join(report['changes']) + '\n\n'
        '104 focused tests passed, including five exact pixel comparisons to the approved previews; static analysis clean. Signatures, version codes, font, assets and live configuration verified.\n'
        'Device/emulator installation was not tested.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': int(match[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
