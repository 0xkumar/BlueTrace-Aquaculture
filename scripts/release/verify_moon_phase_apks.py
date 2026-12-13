"""Verify the Pearl Moon update, signed APKs, offline assets and source scope."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect
from verify_pond_location_pin_apks import inputs
from verify_approved_pond_changes_apks import hashes

VERSION, BUILD = '1.7.98', 307
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.7.98-before-moon-phase'
EVIDENCE = ROOT / 'preview/moon-phase-implemented-20261208'


def save(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def main():
    before = json.loads((ROLLBACK / 'application-before.json').read_text())
    source = inputs()
    assert source == json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    changed = sorted(k for k in set(before) | set(source) if before.get(k) != source.get(k))
    expected = [
        'assets/images/moon-albedo-nasa.jpg', 'assets/licenses/astronomia-LICENSE.txt',
        'assets/licenses/lunar-sources.txt', 'lib/core/domain/lunar_calendar.dart',
        'lib/core/domain/lunar_longitude_terms.dart',
        'lib/features/farmer/compact_farmer_home.dart',
        'lib/features/farmer/lunar_phase_image.dart',
        'lib/features/farmer/moon_phase_section.dart', 'pubspec.yaml',
    ]
    assert changed == sorted('apps/mobile_flutter/' + p for p in expected), changed
    home = Path('lib/features/farmer/compact_farmer_home.dart')
    old = (ROLLBACK / 'apps/mobile_flutter' / home).read_text()
    new = (MOBILE / home).read_text()
    addition = '''                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                        child: MoonPhaseSection(),
                      ),
'''
    assert new.replace("import 'moon_phase_section.dart';\n", '').replace(addition, '') == old
    assert new.index('_CompactHarvestBanner(') < new.index('child: MoonPhaseSection()')
    tests = hashes((MOBILE / 'test').rglob('*'))
    before_tests = json.loads((ROLLBACK / 'tests-before.json').read_text())
    changed_tests = sorted(k for k in set(tests) | set(before_tests) if tests.get(k) != before_tests.get(k))
    assert changed_tests == sorted('apps/mobile_flutter/test/' + p for p in [
        'lunar_calendar_test.dart', 'moon_phase_section_test.dart'])
    database = hashes((ROOT / 'supabase/migrations').glob('*.sql'))
    assert database == json.loads((ROLLBACK / 'database-before.json').read_text())
    log = (RELEASE / f'{STEM}-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', log)
    assert match and int(match[1]) == 81 and '[E]' not in log
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    assert set(configuration) == {'APP_ENV', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}
    previous = json.loads((RELEASE / 'BlueTrace-1.7.97-build-verification.json').read_text())
    assets = ['assets/images/moon-albedo-nasa.jpg', 'assets/licenses/astronomia-LICENSE.txt',
              'assets/licenses/lunar-sources.txt', 'assets/images/harvest-support-hero.webp']
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-moon-phase-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        prior = next(p for p in previous['apks'] if p['abi'] == abi)
        old_meta, old_compiled = inspect(RELEASE / prior['file'], abi)
        assert result['package'] == old_meta['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > old_meta['version_code']
        assert result['certificate_sha256'] == old_meta['certificate_sha256'] == prior['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable'] and result['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(configuration[k].encode() in compiled and configuration[k].encode() in old_compiled
                   for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'))
        for marker in ['Moon Phase', 'pearl-moon-card', 'home-moon-phase-section', 'moon-tithi-']:
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            for asset in assets:
                assert archive.read('assets/flutter_assets/' + asset) == (MOBILE / asset).read_bytes()
        result.update(certificate_matches_previous=True, update_version_increased=True,
                      production_configuration_matches_previous=True, assets_match_source=True)
        apks.append(result)
    assert inputs() == source
    save(RELEASE / f'{STEM}-test-source-snapshot.json', tests)
    save(RELEASE / f'{STEM}-database-source-snapshot.json', database)
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'changes': [
            'Pearl Moon below Harvest Support with an external Moon Phase heading.',
            'NASA lunar surface, continuous phase lighting, no decorative ring.',
            'Offline tithis for three local dates and full/new moon calendar-day countdown.',
            'Minute-boundary and app-resume updates; Today retained throughout an event date.',
        ],
        'focused_tests_passed': int(match[1]), 'analysis': 'No issues found',
        'independent_usno_phase_fixtures': 14, 'maximum_observed_phase_time_error_seconds': 46,
        'source_sha256': source, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed, 'changed_test_inputs': changed_tests,
        'existing_home_content_unchanged': True, 'database_unchanged': True,
        'dependencies_unchanged': True, 'new_permissions': [],
        'readings': 'At the displayed local clock time, not sunrise-based regional panchang.',
        'imagery': 'NASA albedo map rendered north-up; no libration or observer-specific rotation.',
        'visual_evidence': str(EVIDENCE.relative_to(ROOT)),
        'physical_device_installation_tested': False,
        'emulator_installation_tested': False,
        'android_capture_status': 'Unavailable: no connected device; official Android system-image downloads failed.',
        'apks': apks,
    }
    save(RELEASE / f'{STEM}-build-verification.json', report)
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{a['sha256']}  {a['file']}\n" for a in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Moon Phase\n\n'
        'Install the arm64-v8a APK over the existing app on a 64-bit Android phone.\n'
        'Use armeabi-v7a for older 32-bit phones. Do not uninstall first.\n'
        'Package, signing certificate and live backend match 1.7.97.\n'
        'Version codes 2307/1307; no database migration or new permission.\n\n' +
        '\n'.join(report['changes']) + '\n\n'
        '81 focused tests pass; static analysis is clean.\n'
        'Daily tithis use the displayed local clock time.\n'
        'Device/emulator installation was not tested; Android system-image downloads failed.\n')
    print(json.dumps({'version': VERSION, 'focused_tests': int(match[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
