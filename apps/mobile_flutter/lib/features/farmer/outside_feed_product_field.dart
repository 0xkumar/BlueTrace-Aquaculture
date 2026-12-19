import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/inline_manual_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/data/local_feed_products_repository.dart';
import '../../core/data/local_treatment_products_repository.dart';
import '../../core/models/models.dart';
import 'farmer_screens.dart'
    show feedProductsProvider, applicationCatalogProvider;
import 'record_form_design.dart';

class OutsideFeedProductField extends ConsumerStatefulWidget {
  const OutsideFeedProductField({
    super.key,
    required this.name,
    required this.catalogId,
    required this.enabled,
    required this.decoration,
    required this.onSelected,
    this.focusNode,
    this.treatment = false,
    required this.farmId,
  });
  final String name;
  final String? catalogId;
  final String farmId;
  final bool enabled, treatment;
  final InputDecoration decoration;
  final FocusNode? focusNode;
  final void Function(String name, String? catalogId) onSelected;
  @override
  ConsumerState<OutsideFeedProductField> createState() =>
      _OutsideFeedProductFieldState();
}

class _Option {
  const _Option(this.key, this.name, this.catalogId);
  final String key, name;
  final String? catalogId;
}

class _OutsideFeedProductFieldState
    extends ConsumerState<OutsideFeedProductField> {
  String get productKind => widget.treatment ? 'treatment' : 'feed';
  Provider<LocalFeedProductsRepository> get repositoryProvider =>
      widget.treatment
      ? farmTreatmentProductsRepositoryProvider(widget.farmId)
      : farmFeedProductsRepositoryProvider(widget.farmId);
  int revision = 0;
  bool adding = false;
  bool entering = false;
  final input = TextEditingController();
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void enterManually() {
    FocusScope.of(context).unfocus();
    setState(() {
      entering = true;
      input.clear();
      error = null;
    });
    widget.onSelected('', null);
  }

  Future<void> addManually(
    List<FeedProductInfo> catalog, {
    bool showPicker = false,
  }) async {
    if (!widget.enabled || adding) return;
    final repository = ref.read(repositoryProvider);
    FocusScope.of(context).unfocus();
    final name = cleanFeedProductName(input.text);
    if (name.isEmpty && showPicker) {
      setState(() {
        entering = false;
        error = null;
        revision++;
      });
      return;
    }
    if (name.isEmpty || name.length > 120) {
      setState(() => error = 'Enter a product name, up to 120 characters.');
      return;
    }
    setState(() {
      adding = true;
      error = null;
    });
    try {
      final match = catalog
          .where(
            (product) =>
                feedProductNameKey(product.label) == feedProductNameKey(name),
          )
          .firstOrNull;
      final selectedName = match?.label ?? await repository.add(name);
      if (!mounted ||
          !widget.enabled ||
          !identical(repository, ref.read(repositoryProvider))) {
        return;
      }
      if (widget.treatment) {
        ref.invalidate(localTreatmentProductsProvider);
        ref.invalidate(farmTreatmentProductsProvider(widget.farmId));
      } else {
        ref.invalidate(localFeedProductsProvider);
        ref.invalidate(farmFeedProductsProvider(widget.farmId));
      }
      setState(() {
        input.text = selectedName;
        entering = !showPicker;
      });
      widget.onSelected(selectedName, match?.id);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not remember this product. Try adding it again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          adding = false;
          revision++;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.treatment
        ? ref
              .watch(applicationCatalogProvider)
              .whenData(
                (items) => items
                    .map(
                      (item) => FeedProductInfo(id: item.id, label: item.name),
                    )
                    .toList(),
              )
        : ref.watch(feedProductsProvider);
    final local = widget.treatment
        ? ref.watch(farmTreatmentProductsProvider(widget.farmId))
        : ref.watch(farmFeedProductsProvider(widget.farmId));
    final products = catalog.value ?? <FeedProductInfo>[];
    final options =
        products
            .map(
              (product) =>
                  _Option('catalog:${product.id}', product.label, product.id),
            )
            .toList()
          ..sort(
            (a, b) => feedProductNameKey(
              a.name,
            ).compareTo(feedProductNameKey(b.name)),
          );
    final names = options
        .map((option) => feedProductNameKey(option.name))
        .toSet();
    for (final name in local.value ?? <String>[]) {
      if (names.add(feedProductNameKey(name))) {
        options.add(_Option('local:${feedProductNameKey(name)}', name, null));
      }
    }
    var selected = widget.catalogId == null
        ? null
        : options
              .where((option) => option.catalogId == widget.catalogId)
              .firstOrNull;
    selected ??= options
        .where(
          (option) =>
              widget.name.isNotEmpty &&
              feedProductNameKey(option.name) ==
                  feedProductNameKey(widget.name),
        )
        .firstOrNull;
    // Keep historical or remembered choices visible, even after deactivation.
    if (selected == null && widget.name.isNotEmpty) {
      selected = _Option(
        'current:${widget.catalogId}:${widget.name}',
        widget.name,
        widget.catalogId,
      );
      options.add(selected);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entering)
          InlineManualInput(
            inputKey: ValueKey(
              widget.treatment ? 'manual-treatment-name' : 'manual-feed-name',
            ),
            controller: input,
            focusNode: widget.focusNode,
            enabled: widget.enabled && !adding,
            style: RecordFormDesign.value.copyWith(fontSize: 13),
            textCapitalization: TextCapitalization.words,
            maxLength: 120,
            decoration: widget.decoration.copyWith(
              hintText: 'Enter $productKind product name',
              errorText: error,
            ),
            onChanged: (name) {
              setState(() => error = null);
              widget.onSelected(name, null);
            },
            onSubmitted: (_) => addManually(products),
            onSelectSaved: () => addManually(products, showPicker: true),
          )
        else
          AquaDropdownFormField<String>(
            key: ValueKey('outside-product-$revision-${selected?.key}'),
            focusNode: widget.focusNode,
            initialValue: selected?.key,
            isExpanded: true,
            menuMaxHeight: 360,
            style: RecordFormDesign.value.copyWith(fontSize: 13),
            decoration: widget.decoration,
            hint: Text('Choose $productKind product'),
            icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            items: [
              for (final option in options)
                DropdownMenuItem(
                  value: option.key,
                  child: Text(option.name, overflow: TextOverflow.ellipsis),
                ),
              const DropdownMenuItem(
                value: '__manual_feed__',
                child: Text(
                  'Add Manually',
                  style: TextStyle(color: AquaColors.brand),
                ),
              ),
            ],
            onChanged: !widget.enabled || adding
                ? null
                : (value) {
                    if (value == '__manual_feed__') {
                      enterManually();
                      return;
                    }
                    final option = options.firstWhere(
                      (option) => option.key == value,
                    );
                    setState(() => error = null);
                    widget.onSelected(option.name, option.catalogId);
                  },
          ),
        if (adding || catalog.isLoading || local.isLoading)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (catalog.hasError)
          TextButton.icon(
            onPressed: () {
              if (widget.treatment) {
                ref.invalidate(applicationCatalogProvider);
              } else {
                ref.invalidate(feedProductsProvider);
              }
            },
            icon: const Icon(Icons.refresh, size: 16),
            label: Text('Retry $productKind catalog'),
          ),
        if (local.hasError)
          TextButton.icon(
            onPressed: () {
              if (widget.treatment) {
                ref.invalidate(localTreatmentProductsProvider);
              } else {
                ref.invalidate(localFeedProductsProvider);
              }
            },
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Retry saved products'),
          ),
        if (error != null && !entering)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              error!,
              style: const TextStyle(color: AquaColors.danger, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
