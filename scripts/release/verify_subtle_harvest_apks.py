"""Verify the approved Subtle Harvest Support banner and Android updates."""

from datetime import datetime, timezone
import json
import re
import shutil
import subprocess
import zipfile

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect, source_hashes

VERSION, BUILD = '1.8.21', 330
STEM = f'BlueTrace-{VERSION}'
ROLLBACK = RELEASE / 'ui-rollback/1.8.21-before-subtle-harvest'


def permissions(path):
    return sorted(line for line in subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'permissions', str(path)], text=True).splitlines()
        if line.startswith('uses-permission'))


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert source_hashes() == source, 'Application changed during APK build'
    before = json.loads((ROLLBACK / 'application-inputs.json').read_text())
    changed = sorted(key for key in set(source) | set(before) if source.get(key) != before.get(key))
    assert changed == [
        'apps/mobile_flutter/lib/features/farmer/compact_farmer_home.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ], changed
    original = (ROLLBACK / 'compact_farmer_home.dart').read_text()
    expected = original.replace(
        '? 96.0\n            : dense\n            ? 100.0\n            : 108.0)',
        '? 108.0\n            : dense\n            ? 112.0\n            : 120.0)',
    ).replace(
        '// Keep room for the existing copy without increasing the banner height.',
        '// Keep the current photo width with the taller Subtle banner.',
    )
    assert expected != original
    assert (MOBILE / 'lib/features/farmer/compact_farmer_home.dart').read_text() == expected
    tests = (RELEASE / f'{STEM}-focused-tests.log').read_text()
    match = re.search(r'\+(\d+): All tests passed!', tests)
    assert match and '[E]' not in tests, 'Affected tests failed'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-harvest-subtle-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        prior_path = RELEASE / f'BlueTrace-1.8.20-multiple-farms-live-{abi}.apk'
        prior, old_compiled = inspect(prior_path, abi)
        assert metadata['package'] == prior['package'] == 'com.aqualedger.aqualedger_mobile'
        assert metadata['version_name'] == VERSION
        assert metadata['version_code'] == BUILD + offset > prior['version_code']
        assert metadata['certificate_sha256'] == prior['certificate_sha256']
        assert metadata['signature_v2_verified'] and metadata['not_debuggable']
        assert metadata['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(prior_path)
        assert compiled != old_compiled
        for key in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'):
            assert configuration[key].encode() in compiled and configuration[key].encode() in old_compiled
        for marker in ('Best harvest price', 'Explore support', 'home-harvest-banner', 'get_farm_overview_inputs'):
            assert any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')), marker
        with zipfile.ZipFile(target) as archive:
            image = 'assets/images/harvest-support-hero.webp'
            assert archive.read(f'assets/flutter_assets/{image}') == (MOBILE / image).read_bytes()
        metadata.update(certificate_matches_previous=True, permissions_unchanged=True,
                        backend_configuration_matches_previous=True)
        apks.append(metadata)
    assert source_hashes() == source
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Approved Subtle Harvest Support banner: each responsive base height increased by 12 logical pixels.',
        'base_heights': {'compact': 108, 'dense': 112, 'regular': 120},
        'changed_application_inputs': changed, 'source_sha256': source,
        'source_unchanged_during_build': True,
        'affected_checks_passed': int(match[1]), 'flutter_analysis': 'No issues found',
        'visual_evidence': 'preview/harvest-subtle-implemented-20261215',
        'full_suite_repeated': False, 'new_database_migration_required': False,
        'live_database_modified': False, 'physical_device_installation_tested': False,
        'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        f'BlueTrace {VERSION} - Subtle Harvest Support banner\n\n'
        'Approved Subtle height increase: +12 logical pixels before text scaling.\n'
        'Existing text, photo, colors, photo width and tap destination retained.\n'
        'The taller banner remains available through the existing Home scroll.\n\n'
        f'{int(match[1])} affected Flutter checks passed; static analysis found no issues.\n'
        'Package, higher version codes, existing signing certificate, APK integrity and live configuration verified.\n'
        'Physical-device installation was not tested. Full project suite was not repeated for this visual change.\n'
        'This banner update requires no new database migration.\n'
        'Install the appropriate APK over the existing app to retain its local records.\n'
    )
    print(json.dumps({'version': VERSION, 'affected_checks_passed': int(match[1]), 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
