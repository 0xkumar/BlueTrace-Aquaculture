"""Verify the shared compact controls and larger-search release artifacts."""

from datetime import datetime, timezone
import json
import re
import shutil

from verify_other_expenses_apks import MOBILE, RELEASE, inspect, source_hashes

VERSION = '1.7.84'
BUILD = 293
STEM = f'BlueTrace-{VERSION}'


def failures(text):
    return sorted(set(
        line.split('/test/', 1)[1].removesuffix(' [E]').strip()
        for line in text.splitlines() if '[E]' in line
    ))


def passed(log):
    text = log.read_text()
    match = re.search(r'\+(\d+)(?:\s+~\d+)?: All tests passed!', text)
    assert match and '[E]' not in text, f'Tests did not pass: {log}'
    return int(match.group(1))


def main():
    snapshot = json.loads((RELEASE / f'{STEM}-source-snapshot.json').read_text())
    assert snapshot == source_hashes(), 'Application inputs changed during build'
    before = json.loads((RELEASE / f'{STEM}-before-source.json').read_text())
    previous = json.loads((RELEASE / 'BlueTrace-1.7.83-build-verification.json').read_text())
    assert before == previous['source_sha256']
    changed = sorted(p for p in set(snapshot) | set(before) if snapshot.get(p) != before.get(p))
    assert all(p == 'apps/mobile_flutter/pubspec.yaml' or p.startswith((
        'apps/mobile_flutter/lib/features/',
        'apps/mobile_flutter/lib/core/widgets/',
        'apps/mobile_flutter/lib/app/theme.dart',
    )) for p in changed), 'Unexpected change outside UI sources'
    analysis = (RELEASE / f'{STEM}-analysis.log').read_text()
    assert 'No issues found!' in analysis

    current_text = (RELEASE / f'{STEM}-full-tests.log').read_text()
    baseline_text = (RELEASE / f'{STEM}-baseline-full-tests.log').read_text()
    assert 'Some tests failed' in current_text and 'Some tests failed' in baseline_text
    current_failures, baseline_failures = failures(current_text), failures(baseline_text)
    corrected_expectation = ('expert_safety_test.dart: '
                            'Farm Guide opens sourced notes from the simple article list')
    assert corrected_expectation in current_failures
    current_failures.remove(corrected_expectation)
    assert set(current_failures) <= set(baseline_failures), 'New regression failure requires investigation'
    baseline_only_failures = sorted(set(baseline_failures) - set(current_failures))
    expected_path_failures = {
        'purchase_journal_test.dart: day cards contain their heading, aligned purchases and subtotal',
        'purchase_journal_test.dart: ledger, filters and details stay readable at 320.0px and 1.5x text',
        'purchase_journal_test.dart: ledger, filters and details stay readable at 390.0px and 2.0x text',
        'store_activity_screen_test.dart: compact layout renders at normal and narrow widths with larger text',
    }
    assert set(baseline_only_failures) == expected_path_failures
    baseline_path_checks = passed(RELEASE / f'{STEM}-baseline-preview-path-tests.log')
    guide_checks = passed(RELEASE / f'{STEM}-guide-test.log')
    targeted = passed(RELEASE / f'{STEM}-targeted-tests.log')
    capture_count = sum(passed(RELEASE / f'{STEM}-{suffix}.log') for suffix in (
        'visual-tests', 'cycle-visual-tests', 'cycle-large-text-visual-tests',
    ))
    totals = re.findall(r'\+(\d+)\s+~(\d+)\s+-(\d+): Some tests failed[!.]', current_text)
    assert totals, 'Full suite did not finish'
    successful, skipped, _ = map(int, totals[-1])

    configuration = json.loads((RELEASE / '.warehouse-design-check/production-defines.json').read_text())
    assert configuration['APP_ENV'] == 'production'
    public_config = [configuration[k].encode() for k in ('SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')]
    results = []
    for abi, offset in [('arm64-v8a', 2000), ('armeabi-v7a', 1000)]:
        target = RELEASE / f'{STEM}-compact-forms-live-{abi}.apk'
        shutil.copy2(MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk', target)
        result, compiled = inspect(target, abi)
        old, old_compiled = inspect(RELEASE / f'BlueTrace-1.7.83-store-form-live-{abi}.apk', abi)
        assert result['package'] == old['package'] == 'com.aqualedger.aqualedger_mobile'
        assert result['version_name'] == VERSION
        assert result['version_code'] == BUILD + offset > old['version_code']
        assert result['certificate_sha256'] == old['certificate_sha256']
        assert result['signature_v2_verified'] and result['not_debuggable']
        assert result['app_label'] == 'BlueTrace'
        assert all(value in compiled and value in old_compiled for value in public_config)
        assert compiled != old_compiled
        result.update(certificate_matches_previous=True,
                      production_configuration_matches_previous=True)
        results.append(result)
    assert source_hashes() == snapshot
    report = {
        'version': VERSION, 'build_number': BUILD,
        'verified_at_utc': datetime.now(timezone.utc).isoformat(),
        'change': 'Shared 40 dp field baseline across forms; larger 48 dp search bars; content and text scaling may grow taller.',
        'source_unchanged_during_build': True,
        'source_sha256': snapshot, 'changed_application_inputs': changed,
        'flutter_analysis': 'No issues found',
        'targeted_form_checks_passed': targeted,
        'updated_guide_search_check_passed': guide_checks,
        'native_visual_capture_checks_passed': capture_count,
        'visual_evidence': 'preview/form-sizing-implemented-20261203',
        'capture_viewports': [{'width': 390, 'text_scale': 1}, {'width': 320, 'text_scale': 1.4}],
        'full_suite_initial_passed': successful,
        'full_suite_skipped': skipped,
        'full_suite_all_passed': False,
        'initial_sizing_expectation_corrected_and_retested': corrected_expectation,
        'preexisting_failure_count': len(current_failures),
        'preexisting_failures_reproduced_on_before_change_code': current_failures,
        'baseline_application_failure_count': len(baseline_failures) - len(baseline_only_failures),
        'baseline_temporary_path_failures_retested_successfully': baseline_only_failures,
        'baseline_relative_preview_path_checks_passed': baseline_path_checks,
        'new_failures_after_updated_size_expectation': [],
        'baseline_test_source': '/tmp/bluetrace-form-sizing-before-20261203',
        'new_database_migration_required': False,
        'production_database_modified': False, 'installed_on_device': False,
        'apks': results,
    }
    (RELEASE / f'{STEM}-build-verification.json').write_text(json.dumps(report, indent=2) + '\n')
    (RELEASE / f'{STEM}-SHA256SUMS.txt').write_text(''.join(
        f"{a['sha256']}  {a['file']}\n" for a in results))
    (RELEASE / f'{STEM}-update-notes.txt').write_text(
        'BlueTrace 1.7.84\n\n'
        'Normal inputs, dropdowns and date boxes share the Add a Store Record compact baseline.\n'
        'Search bars are larger: 48 dp baseline compared with 40 dp normal fields.\n'
        'Manual-entry icons and Create Block/Other Expenses overrides are normalized.\n'
        'Multiline content and larger accessibility text remain expandable.\n'
        'No database migration or production database change was made for this update.\n\n'
        f'Validation: {targeted} targeted form checks, {guide_checks} updated search check, '
        f'{capture_count} native capture checks; static analysis is clean.\n'
        f'The full regression suite has {len(current_failures)} existing failures, reproduced '
        'on the pre-change source. See build-verification.json and baseline/full test logs.\n'
        'Release APK signatures, package, increasing version codes and production configuration verified.\n'
        'Not installed or tested on a physical Android device.\n')
    print(json.dumps({
        'version': VERSION,
        'targeted_form_checks_passed': targeted,
        'native_visual_capture_checks_passed': capture_count,
        'preexisting_failures': len(current_failures),
        'new_regression_failures': 0,
        'verified_apks': results,
    }, indent=2))


if __name__ == '__main__':
    main()
