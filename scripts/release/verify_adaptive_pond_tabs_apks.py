"""Verify adaptive pond tabs and compatibility with the previous signed release."""
from datetime import datetime, timezone
import hashlib
import json
import re
import shutil

from verify_other_expenses_apks import ROOT, MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.88'
BUILD = 297
STEM = f'BlueTrace-{VERSION}'
VISUALS = ROOT / 'preview/your-ponds-adaptive-tabs-implemented-20261205'


def passing(suffix):
    path = RELEASE / f'{STEM}-{suffix}.log'
    value = path.read_text()
    match = re.search(r'\+(\d+)(?:\s+~\d+)?: All tests passed!', value)
    assert match and '[E]' not in value, f'Failed or incomplete checks: {path.name}'
    return {'log': path.name, 'passed': int(match.group(1))}


def inspect_apks():
    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    public_values = [configuration[k].encode() for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    assert all(public_values)
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        built = MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
        target = RELEASE / f'{STEM}-adaptive-pond-tabs-live-{abi}.apk'
        if not target.exists():
            shutil.copy2(built, target)
        assert target.read_bytes() == built.read_bytes()
        info, compiled = inspect(target, abi)
        previous, previous_compiled = inspect(RELEASE / f'BlueTrace-1.7.87-unified-pond-filter-live-{abi}.apk', abi)
        assert info['package'] == previous['package'] == 'com.aqualedger.aqualedger_mobile'
        assert info['version_name'] == VERSION
        assert info['version_code'] == BUILD + offset > previous['version_code']
        assert info['certificate_sha256'] == previous['certificate_sha256']
        assert info['signature_v2_verified'] and info['not_debuggable'] and info['zip_integrity_verified']
        assert info['app_label'] == 'BlueTrace'
        assert compiled != previous_compiled
        assert all(v in compiled and v in previous_compiled for v in public_values)
        markers = ('pond-primary-tabs', 'pond-filter-apply', 'Filter & sort',
                   'Pond Preparation', 'primary-layout', 'running,preparation,ready', 'running,ready,all')
        assert all(any(m.encode(enc) in compiled for enc in ('utf-8', 'utf-16le')) for m in markers)
        info.update(certificate_matches_previous=True, version_code_exceeds_previous=True,
                    production_configuration_matches_previous=True, adaptive_pond_tabs_present=True)
        results.append(info)
    return results


def main():
    before = json.loads((RELEASE / f'{STEM}-before-source.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.87-build-verification.json').read_text())
    assert before == previous['source_sha256']
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    changed = sorted(k for k in set(snapshot) | set(before) if snapshot.get(k) != before.get(k))
    assert changed == sorted([
        'apps/mobile_flutter/lib/core/data/pond_list_preferences.dart',
        'apps/mobile_flutter/lib/features/farmer/farmer_screens.dart',
        'apps/mobile_flutter/pubspec.yaml',
    ])
    card = json.loads((RELEASE / f'{STEM}-pond-card-verification.json').read_text())
    source = MOBILE / 'lib/features/farmer/farmer_screens.dart'
    backup = RELEASE / 'ui-rollback/1.7.88-before-adaptive-pond-tabs/apps/mobile_flutter/lib/features/farmer/farmer_screens.dart'
    pattern = r'class _PondCard extends StatelessWidget.*?(?=class _PondStateLabel)'
    current_card = re.search(pattern, source.read_text(), re.S).group()
    assert current_card == re.search(pattern, backup.read_text(), re.S).group()
    assert card['sha256'] == hashlib.sha256(current_card.encode()).hexdigest()
    controls = MOBILE / 'lib/features/farmer/pond_list_controls.dart'
    assert controls.read_bytes() == (RELEASE / 'ui-rollback/1.7.88-before-adaptive-pond-tabs/apps/mobile_flutter/lib/features/farmer/pond_list_controls.dart').read_bytes()
    assert 'No issues found!' in (RELEASE / f'{STEM}-analysis-final.log').read_text()
    checks = [passing(s) for s in (
        'affected-pass1', 'affected-pass2', 'unstocked-list-regression',
    )]
    full = (RELEASE / f'{STEM}-full-tests.log').read_text()
    failures = sorted(set(re.findall(r'/test/([^\n]+) \[E\]', full)))
    known = set(previous['preexisting_failures_reproduced_on_before_change_code'])
    assert set(failures) <= known, 'New failures: ' + str(set(failures) - known)
    match = re.search(r'\+(\d+)\s+~(\d+)\s+-(\d+): Some tests failed[!.]', full)
    if match:
        passed, skipped, failed = map(int, match.groups())
    else:
        match = re.search(r'\+(\d+)(?:\s+~(\d+))?: All tests passed!', full)
        assert match, 'Full suite did not finish'
        passed, skipped, failed = int(match[1]), int(match[2] or 0), 0
    assert failed == len(failures)
    database = json.loads((RELEASE / f'{STEM}-database-source.json').read_text())
    assert database == {k: hashlib.sha256((ROOT/k).read_bytes()).hexdigest() for k in database}
    tests = json.loads((RELEASE / f'{STEM}-test-source-snapshot.json').read_text())
    assert tests == {k: hashlib.sha256((ROOT/k).read_bytes()).hexdigest() for k in tests}
    captures = [f'{view}-{width}.png' for view in ('running', 'filter', 'preparation', 'preparation-to-starred', 'ready', 'blocks') for width in (390, 320)]
    captures += [f'defaults-preparation-{preparation}-ready-{ready}-{width}.png' for preparation in ('true', 'false') for ready in ('true', 'false') for width in (390, 320)]
    assert all((VISUALS / name).stat().st_size > 1000 for name in captures)
    first_path = RELEASE / f'{STEM}-apk-inspection-pass1.json'
    if first_path.exists():
        first = json.loads(first_path.read_text())
    else:
        first = inspect_apks()
        first_path.write_text(json.dumps(first, indent=2)+'\n')
    second = inspect_apks()
    assert first == second
    assert snapshot == source_hashes()
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Adaptive default tabs: Running/Ready/All without preparation; Running/Preparation/Ready with both; Running/Preparation/All with preparation only. Defaults use the complete pond list. Existing sizes unchanged.',
        'source_sha256': snapshot, 'source_unchanged_during_build': True,
        'changed_application_inputs': changed, 'pond_cards_and_actions_unchanged': card,
        'flutter_analysis': 'No issues found', 'affected_flutter_checks': checks,
        'full_suite_passed': passed, 'full_suite_skipped': skipped,
        'full_suite_all_passed': not failures,
        'preexisting_failure_count': len(failures),
        'preexisting_failures_reproduced_on_before_change_code': failures,
        'preexisting_failure_baseline': 'BlueTrace-1.7.87-build-verification.json',
        'new_full_suite_failures': [],
        'database_files_unchanged': len(database), 'new_database_migration_required': False,
        'existing_database_prerequisite': 'BlueTrace-1.7.85-database-update.sql',
        'production_database_modified': False, 'installed_on_device': False,
        'visual_evidence': str(VISUALS.relative_to(ROOT)), 'native_capture_files': captures,
        'apk_verification_passes': 2, 'apks': second,
        'notes': 'Relevant checks passed twice. Native captures inspected at 390 px and 320 px; no physical-device installation was available. Full-suite failures match the preceding verified release.',
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2)+'\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(f"{v['sha256']}  {v['file']}\n" for v in second))
    print(json.dumps({k: report[k] for k in ('version', 'affected_flutter_checks', 'full_suite_passed', 'full_suite_skipped', 'preexisting_failure_count', 'new_full_suite_failures', 'apk_verification_passes', 'apks')}, indent=2))


if __name__ == '__main__':
    main()
