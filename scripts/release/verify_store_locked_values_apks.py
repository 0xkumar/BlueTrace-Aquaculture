"""Verify locked Store values without selector arrows and APK update compatibility."""

import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.63'
release.BUILD = 272
release.VARIANT = 'store-locked-values'
release.PREVIOUS_VERSION = '1.7.62'
release.PREVIOUS_VARIANT = 'unified-store'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.63-source-snapshot.json'
release.CHANGE = (
    'Locked Store selectors display their saved values without dropdown arrows. '
    'Editable fields retain their arrows, including switching back to new-product entry. '
    'Apply the same rule to custom package, brand and feed inputs.'
)
release.VISUAL_DIRECTORY = 'preview/store-locked-values-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Product Package Type', 'Total Purchase Price', 'Save changes',
    'store-pl-save', 'Add Existing Product',
)
release.DATABASE_PREREQUISITE = 'No new migration or backend configuration change.'


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.62-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys()
                     if previous.get(name) != current.get(name))
    expected = {
        'apps/mobile_flutter/pubspec.yaml',
        'apps/mobile_flutter/lib/core/widgets/aqua_dropdown.dart',
        'apps/mobile_flutter/lib/core/widgets/inline_manual_input.dart',
        'apps/mobile_flutter/lib/features/farmer/inventory_screen.dart',
    }
    assert set(changed) == expected, changed
    return changed


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.63-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['testing_limit'] = (
            'Flutter widget/repository tests and rendered widget captures; '
            'no physical Android device or emulator installation test.'
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
