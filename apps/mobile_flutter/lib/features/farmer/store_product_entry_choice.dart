import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'compact_record_controls.dart';

class StoreProductEntryChoice extends StatelessWidget {
  const StoreProductEntryChoice({
    super.key,
    required this.category,
    required this.existing,
    required this.onChanged,
    this.enabled = true,
    this.loading = false,
    this.empty = false,
    this.failed = false,
  });

  final String category;
  final bool existing, enabled, loading, empty, failed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioGroup<bool>(
          groupValue: existing,
          onChanged: (value) {
            if (enabled && value != null) onChanged(value);
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final vertical =
                  constraints.maxWidth < 330 ||
                  MediaQuery.textScalerOf(context).scale(13) > 15;
              final options = [
                for (final value in [false, true])
                  InkWell(
                    key: ValueKey('store-product-mode-$category-$value'),
                    onTap: enabled ? () => onChanged(value) : null,
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Transform.scale(
                            scale: .9,
                            child: Radio<bool>(
                              value: value,
                              enabled: enabled,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              value
                                  ? 'Add Existing Product'
                                  : 'Add New Product',
                              style: CompactRecordControls.value,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ];
              return vertical
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: options,
                    )
                  : Row(
                      children: [
                        for (var i = 0; i < options.length; i++)
                          Expanded(flex: i == 0 ? 5 : 6, child: options[i]),
                      ],
                    );
            },
          ),
        ),
        if (loading) const LinearProgressIndicator(),
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'No Existing $category in the Store.',
              key: ValueKey('store-product-mode-empty-$category'),
              style: CompactRecordControls.value.copyWith(
                color: AquaColors.danger,
              ),
            ),
          ),
        if (failed) ...[
          Text(
            'Could not load previous products. Please try again.',
            style: CompactRecordControls.value,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled ? () => onChanged(true) : null,
              child: const Text('Retry previous products'),
            ),
          ),
        ],
      ],
    ),
  );
}
