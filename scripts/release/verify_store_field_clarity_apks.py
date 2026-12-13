"""Verify approved Store field styling and APK update compatibility."""

import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.65'
release.BUILD = 274
release.VARIANT = 'store-field-clarity'
release.PREVIOUS_VERSION = '1.7.64'
release.PREVIOUS_VARIANT = 'delete-unused-purchases'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.65-source-snapshot.json'
release.CHANGE = (
    'Apply the approved Store form design: outlined white editable fields, '
    'pale grey locked details with readable text and lock icons, no locked '
    'dropdown arrows, and pale teal calculated totals labeled Calculated. '
    'Use the same states for additions, existing products and purchase edits.'
)
release.VISUAL_DIRECTORY = 'preview/store-field-clarity-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Calculated', 'Product Package Type', 'Total Purchase Price',
    'Add Existing Product', 'Save changes', 'Delete Purchase',
)
release.DATABASE_PREREQUISITE = (
    'No new database update is needed for the field design. The previously '
    'supplied 1.7.64 database update remains required for purchase deletion '
    'if it has not already been applied.'
)


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.64-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys()
                     if previous.get(name) != current.get(name))
    expected = {
        'apps/mobile_flutter/pubspec.yaml',
        *('apps/mobile_flutter/lib/features/farmer/' + name for name in [
            'compact_record_controls.dart', 'inventory_screen.dart',
            'store_product_name_field.dart', 'store_pl_purchase_form.dart',
        ]),
    }
    assert set(changed) == expected, changed
    return changed


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.65-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['testing_limit'] = (
            'Native Flutter widget/repository tests and rendered widget captures; '
            'no physical Android device or emulator installation test.'
        )
        capture_log = (release.RELEASE / 'BlueTrace-1.7.65-native-captures.log').read_text()
        assert '+2: All tests passed!' in capture_log and '[E]' not in capture_log
        captures = sorted((release.MOBILE.parents[1] / release.VISUAL_DIRECTORY).glob('*.png'))
        assert len(captures) == 80, len(captures)
        report['native_capture_checks_passed'] = 2
        report['native_screenshot_count'] = len(captures)
        path.write_text(json.dumps(report, indent=2) + '\n')
