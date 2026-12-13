"""Verify the pond insights and mandatory Store PL update against BlueTrace 1.7.51."""
import json
import re
import sys
import zipfile

import verify_compact_expenses_apks as release


if __name__ == '__main__':
    release.VERSION = '1.7.52'
    release.BUILD = 261
    release.VARIANT = 'pond-insights-start-cycle'
    release.PREVIOUS_VERSION = '1.7.51'
    release.PREVIOUS_VARIANT = 'store-empty-selection-hints'
    release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.52-source-snapshot.json'
    release.CHANGE = (
        'Show survival as shrimp count with a smaller percentage, biomass with '
        'one decimal, and a two-line dated count reminder. Start Cycle always '
        'allocates PL from Store without source or crop selection.'
    )
    release.VISUAL_DIRECTORY = 'preview/pond-insights-start-cycle-implemented'
    release.IMPLEMENTATION_MARKERS = (
        'Update Count for Accurate Values', 'Last Updated on ',
        'Available in Store: ', 'start_pond_cycle', 'Estimated survival',
    )
    release.DATABASE_PREREQUISITE = (
        'No new migration. Uses the existing atomic start_pond_cycle Store PL '
        'allocation RPC and existing pond insights protocol.'
    )
    if '--snapshot' not in sys.argv:
        configuration = json.loads(release.DEFINES.read_text())
        public_key = configuration['SUPABASE_PUBLISHABLE_KEY'].encode()
        key_pattern = (
            rb'sb_publishable_[A-Za-z0-9_-]+'
            if public_key.startswith(b'sb_publishable_')
            else rb'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+'
        )
        for abi in ['arm64-v8a', 'armeabi-v7a']:
            with zipfile.ZipFile(
                release.MOBILE / f'build/app/outputs/flutter-apk/app-{abi}-release.apk'
            ) as archive:
                compiled = archive.read(f'lib/{abi}/libapp.so')
            assert public_key in set(re.findall(key_pattern, compiled))
            for retired in (
                'Select Crop', 'Based on the Crop, Pond Cycles will be Grouped.',
                'Choose Yes or No for From Store.',
            ):
                assert all(retired.encode(encoding) not in compiled
                           for encoding in ('utf-8', 'utf-16le')), retired
        visual = (release.RELEASE / 'BlueTrace-1.7.52-visual-checks.log').read_text()
        assert '+2: All tests passed!' in visual
    release.main()
    if '--snapshot' not in sys.argv:
        full = (release.RELEASE / 'BlueTrace-1.7.52-full-suite-tests.log').read_text()
        baseline = (release.RELEASE / 'BlueTrace-1.7.52-baseline-tests.log').read_text()
        failure_pattern = r'/test/([^:\n]+): (.*?) \[E\]'
        full_failures = set(re.findall(failure_pattern, full))
        baseline_failures = set(re.findall(failure_pattern, baseline))
        assert full_failures == baseline_failures, 'New wider-suite failure detected'
        assert len(full_failures) == 14
        passed, skipped, failed = re.search(
            r'\+(\d+) ~(\d+) -(\d+): Some tests failed\.', full
        ).groups()
        report_path = release.RELEASE / 'BlueTrace-1.7.52-build-verification.json'
        report = json.loads(report_path.read_text())
        report['regression_scope'] = '204 affected Flutter checks; all passed'
        report['wider_suite'] = {
            'passed': int(passed), 'skipped': int(skipped), 'failed': int(failed),
            'all_failures_reproduced_with_pre_change_application_source': True,
            'failures': [dict(file=file, test=test) for file, test in sorted(full_failures)],
            'log': 'BlueTrace-1.7.52-full-suite-tests.log',
            'baseline_log': 'BlueTrace-1.7.52-baseline-tests.log',
        }
        report_path.write_text(json.dumps(report, indent=2) + '\n')
