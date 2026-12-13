"""Verify the signed Pond Preparation update and preserve its validation evidence."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil
from pathlib import Path
from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.85'
BUILD = 294
STEM = f'BlueTrace-{VERSION}'

def passing(suffix):
    log = RELEASE / f'{STEM}-{suffix}.log'
    value = log.read_text()
    found = re.search(r'\+(\d+)(?:\s+~\d+)?: All tests passed!', value)
    assert found and '[E]' not in value, f'Checks failed: {log.name}'
    return {'log': log.name, 'passed': int(found.group(1))}

def failures(value):
    return sorted(set(re.findall(r'/test/([^\n]+) \[E\]', value)))

def verify_apks():
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    public_configuration = [configuration[k].encode() for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-pond-preparation-live-{abi}.apk'
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        if not target.exists():
            shutil.copy2(built, target)
        assert target.read_bytes() == built.read_bytes(), 'Release APK differs from build output'
        info, compiled = inspect(target, abi)
        previous, old_compiled = inspect(RELEASE / f'BlueTrace-1.7.84-compact-forms-live-{abi}.apk', abi)
        assert info['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert info['version_name'] == VERSION
        assert info['version_code'] == BUILD + offset > previous['version_code']
        assert info['certificate_sha256'] == previous['certificate_sha256']
        assert info['signature_v2_verified'] and info['not_debuggable'] and info['zip_integrity_verified']
        assert info['app_label'] == 'BlueTrace'
        assert compiled != old_compiled
        assert all(v in compiled and v in old_compiled for v in public_configuration)
        assert all(any(marker.encode(encoding) in compiled for encoding in ('utf-8', 'utf-16le')) for marker in (
            'get_pond_preparation_summaries', 'get_pond_preparation_history',
            'Pond Preparation', 'You can Add Pond Preparation Data now',
        )), 'Preparation implementation missing from compiled application'
        info.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True,
                    preparation_implementation_present=True)
        results.append(info)
    return results

def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    before = json.loads((RELEASE / f'{STEM}-before-source.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.84-build-verification.json').read_text())
    assert before == previous['source_sha256'], 'Baseline differs from the preceding verified release'
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis.log').read_text()
    tests = [passing(suffix) for suffix in ('record-tests', 'ui-tests', 'preparation-repository-tests', 'second-pass-tests', 'archive-filter-pass1', 'archive-filter-pass2')]
    database_logs = []
    for number in (1, 2):
        log = RELEASE / f'{STEM}-database-pass{number}.log'
        value = log.read_text()
        assert 'FAIL' not in value and 'ERROR' not in value
        assert 'PASS preparation and current-schema regressions on a fresh database; migration reapplied safely.' in value
        database_logs.append({'log': log.name, 'passed_sql_suites': value.count('PASS ')-1})
    full = (RELEASE / f'{STEM}-full-tests-final.log').read_text()
    findings = failures(full)
    known = set(previous['preexisting_failures_reproduced_on_before_change_code'])
    assert set(findings) <= known, 'New full-suite failures: ' + str(set(findings)-known)
    totals = re.findall(r'\+(\d+)\s+~(\d+)\s+-(\d+): Some tests failed[!.]', full)
    assert totals, 'Full regression suite did not finish'
    successful, skipped, failed = map(int, totals[-1])
    assert failed == len(findings)
    migration = ROOT / 'supabase/migrations/202612050001_pond_preparation.sql'
    update = RELEASE / f'{STEM}-database-update.sql'
    assert migration.read_bytes() == update.read_bytes()
    # Independently rerun manifest, signing, configuration and ZIP checks twice.
    first_apks = verify_apks()
    second_apks = verify_apks()
    assert first_apks == second_apks
    assert source_hashes() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Optional Pond Preparation before actual stocking; three pond states, Store-backed treatments, next-cycle costs and phase filters.',
        'source_unchanged_during_build': True, 'source_sha256': snapshot,
        'changed_application_inputs': sorted(p for p in set(snapshot)|set(before) if snapshot.get(p)!=before.get(p)),
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': tests,
        'clean_database_verification_passes': database_logs,
        'full_suite_passed': successful, 'full_suite_skipped': skipped,
        'full_suite_all_passed': not findings,
        'preexisting_failure_count': len(findings),
        'preexisting_failures_reproduced_on_before_change_code': findings,
        'new_full_suite_failures': [],
        'preexisting_sql_fixture_evidence': 'BlueTrace-1.7.85-legacy-sql-fixture-findings.json',
        'visual_evidence': 'preview/pond-preparation-implemented-20261205',
        'native_capture_files': sorted(p.name for p in (ROOT / 'preview/pond-preparation-implemented-20261205').glob('*.png')),
        'apk_verification_passes': 2, 'apks': second_apks,
        'database_update_file': update.name,
        'database_update_sha256': hashlib.sha256(update.read_bytes()).hexdigest(),
        'new_database_migration_required': True,
        'production_database_modified': False, 'installed_on_device': False,
        'notes': 'Affected preparation checks pass. Full-suite failures match known pre-feature fixtures; no physical-device installation was available.',
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2)+'\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{item['sha256']}  {item['file']}\n" for item in second_apks)+
        f"{report['database_update_sha256']}  {update.name}\n")
    print(json.dumps({'version': VERSION, 'apk_verification_passes': 2,
        'affected_checks': tests, 'database_passes': database_logs,
        'full_suite_passed': successful, 'preexisting_failures': len(findings),
        'new_failures': [], 'apks': second_apks}, indent=2))

if __name__ == '__main__':
    main()
