import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/domain/store_repeat_purchase.dart';
import '../../core/domain/store_product_name.dart';
import 'compact_record_controls.dart';

class StoreProductNameField extends ConsumerStatefulWidget {
  const StoreProductNameField({
    super.key,
    required this.farmId,
    required this.category,
    required this.controller,
    required this.enabled,
    this.onProductSelected,
    this.onNameCommitted,
  });

  final String farmId, category;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<StoreRepeatPurchase>? onProductSelected;
  final ValueChanged<String>? onNameCommitted;

  @override
  ConsumerState<StoreProductNameField> createState() =>
      _StoreProductNameFieldState();
}

class _StoreProductNameFieldState extends ConsumerState<StoreProductNameField> {
  final focus = FocusNode();
  bool requested = false;

  @override
  void initState() {
    super.initState();
    focus.addListener(_focusChanged);
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(StoreProductNameField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (focus.hasFocus) requested = true;
    });
  }

  void _focusChanged() {
    _changed();
    if (!focus.hasFocus && widget.enabled) {
      widget.onNameCommitted?.call(widget.controller.text);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    focus.dispose();
    super.dispose();
  }

  String _searchKey(String text) => storeProductNameKey(text);

  @override
  Widget build(BuildContext context) {
    final names = <String, String>{};
    final products = <StoreRepeatPurchase>[];
    void include(String raw) {
      final value = raw.trim();
      if (value.isNotEmpty && value.length <= 120) {
        // Keep meaningful internal spacing when selecting an existing product.
        names.putIfAbsent(value.toLowerCase(), () => value);
      }
    }

    if (requested) {
      products.addAll(
        (ref.watch(storeSavedProductsProvider(widget.farmId)).asData?.value ??
                <StoreRepeatPurchase>[])
            .where((product) => product.category == widget.category),
      );
      for (final product in products) {
        include(product.name);
      }
    }
    final query = _searchKey(widget.controller.text);
    final suggestions =
        <({String name, String label, StoreRepeatPurchase? product})>[
              for (final product in products)
                (name: product.name, label: product.label, product: product),
              for (final name in names.values)
                if (!products.any(
                  (p) => _searchKey(p.name) == _searchKey(name),
                ))
                  (name: name, label: name, product: null),
            ]
            .where((option) => _searchKey(option.name).contains(query))
            .take(6)
            .toList();

    return TextFieldTapRegion(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: const ValueKey('inventory-name'),
            controller: widget.controller,
            focusNode: focus,
            enabled: widget.enabled,
            style: CompactRecordControls.storeValue(locked: !widget.enabled),
            textCapitalization: TextCapitalization.words,
            decoration: CompactRecordControls.storeInput(
              widget.category == 'Probiotics'
                  ? 'e.g. CP soil probiotic'
                  : 'Enter product name',
              locked: !widget.enabled,
            ).copyWith(errorMaxLines: 3),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a product name'
                : value.trim().length > 120
                ? 'Use up to 120 characters'
                : null,
          ),
          if (widget.enabled &&
              focus.hasFocus &&
              query.isNotEmpty &&
              suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Material(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: AquaColors.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final option in suggestions)
                      InkWell(
                        onTap: () {
                          widget.controller.value = TextEditingValue(
                            text: option.name,
                            selection: TextSelection.collapsed(
                              offset: option.name.length,
                            ),
                          );
                          focus.unfocus();
                          if (option.product case final product?) {
                            widget.onProductSelected?.call(product);
                          }
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Text(
                              option.label,
                              style: CompactRecordControls.value,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
