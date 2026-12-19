"""Verify the multiple-farm test APKs and record their required SQL update."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, SDK, inspect

STEM = 'BlueTrace-1.8.20'


def checks(path):
    text = path.read_text()
    progress = re.findall(r'\+(\d+)(?: ~\d+)?(?: -\d+)?:', text)
    failures = re.findall(r'/test/([^/:]+\.dart): (.*?) \[E\]', text)
    return {'log': path.name, 'passed': int(progress[-1]) if progress else 0,
            'all_passed': 'All tests passed!' in text, 'failures': [
                {'file': file, 'test': name} for file, name in failures]}


def permissions(apk):
    return sorted(line for line in subprocess.check_output(
        [str(SDK / 'aapt2'), 'dump', 'permissions', str(apk)], text=True).splitlines()
        if line.startswith('uses-permission'))


def main():
    source = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert all(hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == digest
               for path, digest in source.items()), 'Application changed during build'
    focused = checks(RELEASE / f'{STEM}-focused-tests.log')
    assert focused['all_passed'] and not focused['failures']
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    db_checks = (RELEASE / f'{STEM}-database-tests.log').read_text()
    assert 'FAIL' not in db_checks and 'ERROR:' not in db_checks
    for marker in ['PASS multiple_farms_smoke', 'PASS Legacy blocks split by farm',
                   'PASS clean_farm_reset_smoke', 'PASS Concurrent report save']:
        assert marker in db_checks, marker
    config = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert config['APP_ENV'] == 'production'
    assert all(config[key] for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'])
    apks = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-multiple-farms-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        metadata, compiled = inspect(target, abi)
        previous = RELEASE / f'BlueTrace-1.8.19-moon-height-live-{abi}.apk'
        prior, old_compiled = inspect(previous, abi)
        assert metadata['package'] == prior['package'] == 'com.aqualedger.aqualedger_mobile'
        assert metadata['version_name'] == '1.8.20'
        assert metadata['version_code'] == 329 + offset > prior['version_code']
        assert metadata['certificate_sha256'] == prior['certificate_sha256']
        assert metadata['signature_v2_verified'] and metadata['not_debuggable']
        assert metadata['app_label'] == 'BlueTrace'
        assert permissions(target) == permissions(previous)
        assert compiled != old_compiled
        for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']:
            assert config[key].encode() in compiled and config[key].encode() in old_compiled
        for marker in ['Switch Farm', 'Farm Settings', 'Create Farm', 'create_farm_workspace',
                       'get_farm_team', 'remove_farm_team_member', 'get_farm_report_cycles',
                       'get_farm_overview_inputs', 'reset_farm_data_cleanly']:
            assert any(marker.encode(encoding) in compiled for encoding in ['utf-8', 'utf-16le']), marker
        metadata.update(certificate_matches_previous=True,
                        permissions_unchanged=True, backend_configuration_matches_previous=True)
        apks.append(metadata)
    update = RELEASE / f'{STEM}-database-update.sql'
    migrations = [ROOT / 'supabase/migrations' / name for name in [
        '202612140001_clean_farm_reset.sql', '202612140002_multiple_farms.sql']]
    assert update.read_text() == '\n\n'.join(path.read_text() for path in migrations)
    full_log = RELEASE / f'{STEM}-final-full-tests.log'
    assert any(marker in full_log.read_text() for marker in ['All tests passed!', 'Some tests failed.']), 'Full test run is still in progress'
    report = {
        'version': '1.8.20', 'build_number': 329,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'source_sha256': source, 'source_unchanged_during_build': True,
        'focused_tests': focused, 'full_suite': checks(full_log),
        'flutter_analysis': 'No issues found',
        'database_checks': db_checks.strip().splitlines(),
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'database_update_required_before_testing': True,
        'live_database_modified': False, 'installed_device_tested': False,
        'apks': apks,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{apk['sha256']}  {apk['file']}\n" for apk in apks) +
        f"{report['database_update_sha256']}  {update.name}\n")
    print(json.dumps({'version': report['version'], 'focused_tests_passed': focused['passed'],
                      'full_suite': report['full_suite'], 'apks': apks}, indent=2))


if __name__ == '__main__':
    main()
