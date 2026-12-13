"""Verify limited purchase editing, softer field outlines and APK updates."""

import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.66'
release.BUILD = 275
release.VARIANT = 'purchase-edit-limits'
release.PREVIOUS_VERSION = '1.7.65'
release.PREVIOUS_VARIANT = 'store-field-clarity'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.66-source-snapshot.json'
release.CHANGE = (
    'Purchase edits allow date, quantity and permitted unit-price changes only. '
    'All product identity, package, weight and unit fields stay locked, even '
    'for unused purchases. Reject counts below actual use before stock rounding. '
    'Use thinner, lighter normal field outlines. PL bonus, transport and price '
    'unit are fixed during editing; existing valuation and access rules remain.'
)
release.VISUAL_DIRECTORY = 'preview/store-purchase-edit-limits-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Product details are fixed.', 'Enter enough units to cover this amount.',
    'Calculated', 'Delete Purchase', 'Save changes',
)
release.DATABASE_PREREQUISITE = (
    'No new database migration is needed. Existing Store correction APIs '
    'already enforce the current consumed-stock floor. The prior 1.7.64 '
    'database update remains needed for Delete Purchase if not already applied.'
)


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.65-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys()
                     if previous.get(name) != current.get(name))
    expected = {
        'apps/mobile_flutter/pubspec.yaml',
        *('apps/mobile_flutter/lib/features/farmer/' + name for name in [
            'compact_record_controls.dart', 'inventory_screen.dart',
            'store_pl_purchase_form.dart',
        ]),
    }
    assert set(changed) == expected, changed
    return changed


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.66-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['testing_limit'] = (
            'Native Flutter widget/repository checks and rendered captures; '
            'no physical Android-device installation test.'
        )
        log = (release.RELEASE / 'BlueTrace-1.7.66-native-captures.log').read_text()
        assert '+2: All tests passed!' in log and '[E]' not in log
        captures = sorted((release.MOBILE.parents[1] / release.VISUAL_DIRECTORY).glob('*.png'))
        assert len(captures) == 84, len(captures)
        report['native_capture_checks_passed'] = 2
        report['native_screenshot_count'] = len(captures)
        path.write_text(json.dumps(report, indent=2) + '\n')
