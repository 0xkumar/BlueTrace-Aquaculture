import 'package:flutter/material.dart';

import '../../core/domain/store_feed_catalog.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'compact_record_controls.dart';

class StoreRecordCategoryField extends StatelessWidget {
  const StoreRecordCategoryField({
    super.key,
    required this.category,
    required this.onChanged,
    this.enabled = true,
    this.showError = false,
    this.categories = storeRecordCategories,
  });

  final String? category;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final bool showError;
  final List<String> categories;

  @override
  Widget build(BuildContext context) => CompactRecordLabel(
    'Select Category',
    AquaDropdownFormField<String>(
      key: ValueKey('store-category-$category'),
      initialValue: category,
      hideDisabledIcon: true,
      style: CompactRecordControls.storeValue(locked: !enabled),
      decoration: CompactRecordControls.storeInput('', locked: !enabled)
          .copyWith(
            errorText: showError && category == null
                ? 'Select a category'
                : null,
          ),
      hint: Text('Select Category', style: CompactRecordControls.storeHint),
      validator: (value) => value == null ? 'Select a category' : null,
      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
      items: [
        for (final value in categories)
          DropdownMenuItem(value: value, child: Text(value)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null && value != category) onChanged(value);
            }
          : null,
    ),
  );
}
