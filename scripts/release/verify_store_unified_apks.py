"""Verify the shared Store purchase form update and in-place APK compatibility."""

import json
import sys

import verify_compact_expenses_apks as release

release.VERSION = '1.7.62'
release.BUILD = 271
release.VARIANT = 'unified-store'
release.PREVIOUS_VERSION = '1.7.61'
release.PREVIOUS_VARIANT = 'session-drafts'
release.SNAPSHOT = release.RELEASE / 'BlueTrace-1.7.62-source-snapshot.json'
release.CHANGE = (
    'Use Add a Store Record category forms for purchase history corrections, '
    'including PL. Existing-product selection and saved-product recommendations '
    'fill and lock product identity, packaging, weight and measurement; users '
    'enter quantity and unit price. Preserve saved rates and access restrictions.'
)
release.VISUAL_DIRECTORY = 'preview/store-unified-purchases-implemented'
release.IMPLEMENTATION_MARKERS = (
    'Product Package Type', 'Total Purchase Price', 'Save changes',
    'store-pl-save', 'Add Existing Product',
)
release.DATABASE_PREREQUISITE = 'No new migration or backend configuration change.'


def validate_source():
    previous = json.loads(
        (release.RELEASE / 'BlueTrace-1.7.61-source-snapshot.json').read_text())
    current = json.loads(release.SNAPSHOT.read_text())
    changed = sorted(name for name in previous.keys() | current.keys()
                     if previous.get(name) != current.get(name))
    expected = {
        'apps/mobile_flutter/pubspec.yaml',
        'apps/mobile_flutter/lib/core/domain/store_repeat_purchase.dart',
        *('apps/mobile_flutter/lib/features/farmer/' + name for name in [
            'inventory_screen.dart', 'purchase_journal_detail.dart',
            'store_edit_screen.dart', 'store_pl_purchase_form.dart',
            'store_product_name_field.dart',
        ]),
    }
    assert set(changed) == expected, changed
    return changed


if __name__ == '__main__':
    changes = validate_source() if '--snapshot' not in sys.argv else []
    release.main()
    if '--snapshot' not in sys.argv:
        path = release.RELEASE / 'BlueTrace-1.7.62-build-verification.json'
        report = json.loads(path.read_text())
        report['changed_application_inputs'] = changes
        report['testing_limit'] = (
            'Flutter widget/repository tests and rendered widget captures; '
            'no physical Android device or emulator installation test.'
        )
        path.write_text(json.dumps(report, indent=2) + '\n')
