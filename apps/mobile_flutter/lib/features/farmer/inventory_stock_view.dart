import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/data/inventory_repository.dart';
import '../../core/domain/store_feed_catalog.dart';
import '../../core/domain/store_pl_purchase.dart';
import 'inventory_design.dart';
import 'inventory_product_stock_view.dart';
import 'store_pl_stock_view.dart';
import 'store_typography.dart';
import 'warehouse_stock_table.dart';
import '../../core/widgets/form_control_design.dart';

String _categoryLabel(String category) => switch (category) {
  'Other' => 'Others',
  'PL Purchase' => 'PL',
  _ => category,
};
String _sectionLabel(String category) => _categoryLabel(category);

bool warehouseProductMatches(InventoryItem item, String query) =>
    '${stockProductName(item)} ${item.name} ${item.data['brand'] ?? ''} ${item.feedCode ?? ''} ${item.category} ${_categoryLabel(item.category)}'
        .toLowerCase()
        .contains(query.trim().toLowerCase());

class InventoryStockView extends StatefulWidget {
  const InventoryStockView({
    super.key,
    required this.items,
    required this.category,
    required this.search,
    required this.searchController,
    required this.onCategoryChanged,
    required this.onSearchChanged,
    required this.onRefresh,
    required this.onAdd,
    required this.showOutOfStock,
    required this.onShowOutOfStockChanged,
    this.canViewValues = false,
    this.accessLoading = false,
    this.onAccessRetry,
    this.onViewProduct,
    this.plBalance,
    this.onPlRetry,
    this.onViewPl,
  });

  final AsyncValue<StorePlBalance>? plBalance;
  final VoidCallback? onPlRetry, onViewPl;
  final List<InventoryItem> items;
  // 'All' shows the complete warehouse; any other value filters this visit.
  final String category, search;
  final TextEditingController searchController;
  final ValueChanged<String> onCategoryChanged, onSearchChanged;
  final Future<void> Function() onRefresh;
  final VoidCallback onAdd;
  final bool showOutOfStock, canViewValues, accessLoading;
  final VoidCallback? onAccessRetry;
  final ValueChanged<bool> onShowOutOfStockChanged;
  final ValueChanged<InventoryItem>? onViewProduct;

  @override
  State<InventoryStockView> createState() => _InventoryStockViewState();
}

class _InventoryStockViewState extends State<InventoryStockView> {
  final _scroll = ScrollController();
  double _controlsExtent = 72;
  int _navigationRequest = 0;

  @override
  void didUpdateWidget(InventoryStockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      _scheduleScrollToTop(animate: true);
    } else if (oldWidget.search != widget.search) {
      _scheduleScrollToTop(animate: false);
    }
    // Visibility only changes the rows. Keep the existing scroll position;
    // category changes and search are the only actions that move the list.
  }

  void _scheduleScrollToTop({required bool animate}) {
    final request = ++_navigationRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_scroll.hasClients || request != _navigationRequest) {
        return;
      }
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scroll.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.search.trim();
    // Old archive metadata never hides a product. Zero balances are controlled
    // only by the explicit visibility switch; no data mutation is required.
    final stock = widget.items
        .where(
          (item) =>
              inventoryCategories.contains(item.category) &&
              item.isSelectable &&
              (widget.category == 'All' || item.category == widget.category),
        )
        .toList();
    final matching = stock
        .where((item) => warehouseProductMatches(item, query))
        .toList();
    final visible = matching
        .where((item) => widget.showOutOfStock || item.remaining > 0)
        .toList();
    final groups = <String, List<InventoryItem>>{
      for (final category in inventoryCategories)
        if ((widget.category == 'All' || category == widget.category) &&
            (query.isEmpty ||
                matching.any((item) => item.category == category)))
          category: visible.where((item) => item.category == category).toList()
            ..sort(_compareProducts),
    };
    final showPl =
        widget.plBalance != null &&
        (widget.category == 'All' || widget.category == 'PL Purchase') &&
        (query.isEmpty ||
            'vannamei pl purchase shrimp'.contains(query.toLowerCase()));
    final scale = MediaQuery.textScalerOf(context);
    final gutter = MediaQuery.sizeOf(context).width >= 600 ? 28.0 : 20.0;
    double textWidth(String text, double size, FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(
            context,
          ).style.copyWith(fontSize: size, fontWeight: weight),
        ),
        textDirection: Directionality.of(context),
        textScaler: scale,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final stackedControls =
        textWidth('Your stock', 15, FontWeight.w700) +
            textWidth('Show out of stock', 14, FontWeight.w400) +
            82 >
        MediaQuery.sizeOf(context).width - gutter * 2;
    // At larger text sizes the visibility label can occupy two lines.
    final switchHeight = math.max(
      48.0,
      scale.scale(14) * 1.5 * (stackedControls ? 2 : 1) + 2,
    );
    _controlsExtent =
        (stackedControls ? scale.scale(15) * 1.4 + 8 : 0) + switchHeight + 12;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: CustomScrollView(
              key: const ValueKey('inventory-stock-list'),
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        _StoreValueCard(
                          items: stock,
                          category: widget.category,
                          plBalance:
                              widget.category == 'All' ||
                                  widget.category == 'PL Purchase'
                              ? widget.plBalance
                              : null,
                          canViewValues: widget.canViewValues,
                          accessLoading: widget.accessLoading,
                          onAccessRetry: widget.onAccessRetry,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const ValueKey('inventory-search'),
                          controller: widget.searchController,
                          onChanged: widget.onSearchChanged,
                          textInputAction: TextInputAction.search,
                          style: StoreTypography.filterLabel,
                          decoration: FormControlDesign.search(
                            InputDecoration(
                              hintText: widget.category == 'All'
                                  ? 'Search stock'
                                  : 'Search ${_categoryLabel(widget.category)} stock',
                              fillColor: InventoryPalette.background,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 44,
                                minHeight: 44,
                              ),
                              suffixIconConstraints:
                                  const BoxConstraints.tightFor(
                                    width: 44,
                                    height: 44,
                                  ),
                              prefixIcon: const Icon(
                                Icons.search,
                                size: 20,
                                color: InventoryPalette.muted,
                              ),
                              suffixIcon: widget.search.isEmpty
                                  ? null
                                  : IconButton(
                                      key: const ValueKey(
                                        'inventory-search-clear',
                                      ),
                                      tooltip: 'Clear search',
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 44,
                                            height: 44,
                                          ),
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () {
                                        widget.searchController.clear();
                                        widget.onSearchChanged('');
                                      },
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _WarehouseHeaderDelegate(
                    extent: _controlsExtent,
                    child: Material(
                      color: Colors.white,
                      child: _WarehouseStockControls(
                        stacked: stackedControls,
                        gutter: gutter,
                        showOutOfStock: widget.showOutOfStock,
                        onChanged: widget.onShowOutOfStockChanged,
                      ),
                    ),
                  ),
                ),
                if (groups.isEmpty && !showPl)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    sliver: SliverToBoxAdapter(child: _emptyState()),
                  ),
                for (final group in groups.entries)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 20),
                    sliver: SliverToBoxAdapter(
                      child: _categorySection(
                        group.key,
                        group.value,
                        matching
                            .where((item) => item.category == group.key)
                            .toList(),
                      ),
                    ),
                  ),
                if (showPl)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 20),
                    sliver: SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.zero,
                        child: StorePlStockView(
                          balance: widget.plBalance!,
                          canViewValues: widget.canViewValues,
                          onRetry: widget.onPlRetry,
                          onTap: widget.onViewPl,
                          showOutOfStock: widget.showOutOfStock,
                        ),
                      ),
                    ),
                  ),
                // Leave breathing room below the final stock section.
                const SliverToBoxAdapter(child: SizedBox(height: 4)),
              ],
            ),
          ),
        ),
        StoreRecordAction(
          buttonKey: const ValueKey('warehouse-add-record'),
          label: widget.category == 'All'
              ? 'Add a Store Record'
              : 'Add ${_categoryLabel(widget.category)}',
          onPressed: widget.onAdd,
        ),
      ],
    );
  }

  int _compareProducts(InventoryItem a, InventoryItem b) {
    final availability = (a.remaining > 0 ? 0 : 1).compareTo(
      b.remaining > 0 ? 0 : 1,
    );
    if (availability != 0) return availability;
    if (a.category == 'Feed' && b.category == 'Feed') {
      final brand = (a.data['brand'] as String? ?? '').toLowerCase().compareTo(
        (b.data['brand'] as String? ?? '').toLowerCase(),
      );
      if (brand != 0) return brand;
      final code = compareStoreFeedCodes(
        a.data['brand'] as String? ?? '',
        a.feedCode ?? '',
        b.feedCode ?? '',
      );
      if (code != 0) return code;
    }
    final name = stockProductName(
      a,
    ).toLowerCase().compareTo(stockProductName(b).toLowerCase());
    if (name != 0) return name;
    final weight = (a.packageWeight ?? 0).compareTo(b.packageWeight ?? 0);
    return weight == 0 ? a.id.compareTo(b.id) : weight;
  }

  Widget _emptyState() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        const Icon(
          Icons.search_off_outlined,
          color: InventoryPalette.muted,
          size: 28,
        ),
        const SizedBox(height: 12),
        const Text(
          'No products match your search.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          widget.category == 'All'
              ? 'Try a brand, product name or category.'
              : 'Try a brand or product name in this category.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: InventoryPalette.muted),
        ),
        TextButton(
          key: const ValueKey('warehouse-clear-filters'),
          onPressed: () {
            widget.searchController.clear();
            widget.onSearchChanged('');
          },
          child: const Text('Clear search'),
        ),
      ],
    ),
  );

  Widget _categorySection(
    String category,
    List<InventoryItem> products,
    List<InventoryItem> allProducts,
  ) {
    final value = _StockValue(allProducts, canViewValues: widget.canViewValues);
    final outOfStock = allProducts.where((item) => item.remaining == 0).length;
    return Semantics(
      key: ValueKey('warehouse-category-section-$category'),
      child: Padding(
        padding: EdgeInsets.zero,
        child: WarehouseStockGroup(
          category: category,
          title: _sectionLabel(category),
          subtitle:
              '${products.length} ${products.length == 1 ? 'product' : 'products'}${value.isPartial ? ' · Known value' : ''}',
          value: Text(
            value.label,
            key: ValueKey('warehouse-category-total-$category'),
          ),
          child: products.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Text(
                    outOfStock > 0
                        ? '$outOfStock ${outOfStock == 1 ? 'product is' : 'products are'} out of stock. Turn on “Show out of stock” to see ${outOfStock == 1 ? 'it' : 'them'}.'
                        : 'No products recorded in this category.',
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: InventoryPalette.muted,
                    ),
                  ),
                )
              : WarehouseStockTable(
                  category: category,
                  rows: [
                    for (final item in products)
                      WarehouseStockRow(
                        key: ValueKey('warehouse-product-${item.id}'),
                        onTap: widget.onViewProduct == null
                            ? null
                            : () => widget.onViewProduct!(item),
                        product: Text(
                          stockProductName(item),
                          key: ValueKey('warehouse-product-name-${item.id}'),
                          style: StoreTypography.productName,
                        ),
                        description:
                            stockPackageCount(item, item.remaining) != null
                            ? stockPackageDescription(item)
                            : item.unit == 'L'
                            ? 'Pack size unavailable'
                            : 'Stock product',
                        available:
                            '${stockDisplayNumber(item.available)} ${item.unit}',
                        depleted: item.remaining == 0,
                        availableNote: item.blocked > 0
                            ? '${stockDisplayNumber(item.blocked)} ${item.unit} blocked'
                            : item.isRetired
                            ? 'Retired pack option'
                            : item.remaining == 0
                            ? 'Out of stock'
                            : stockPackageCount(item, item.remaining),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _WarehouseHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _WarehouseHeaderDelegate({required this.extent, required this.child});
  final double extent;
  final Widget child;
  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;
  @override
  bool shouldRebuild(_WarehouseHeaderDelegate oldDelegate) => true;
}

// A missing price is different from a recorded zero cost. Keep that distinction
// when older servers or restricted farm roles do not return price information.
class _StockValue {
  _StockValue(
    List<InventoryItem> items, {
    required this.canViewValues,
    AsyncValue<StorePlBalance>? plBalance,
  }) {
    if (plBalance != null) {
      final balance = plBalance.asData?.value;
      final value = balance == null || !balance.hasRemainingCost
          ? null
          : double.tryParse(balance.remainingCost);
      if (balance != null && balance.totalPl == 0) {
        // Empty PL stock contributes zero even on an older quantities-only API.
      } else if (value == null || !value.isFinite || value < 0) {
        missing++;
      } else if (balance!.totalPl > 0) {
        total += value;
        priced++;
      }
    }
    for (final item in items.where((item) => item.remaining > 0)) {
      final value = item.remainingValue;
      if (value == null) {
        missing++;
      } else {
        total += value;
        priced++;
      }
    }
  }
  final bool canViewValues;
  double total = 0;
  int missing = 0, priced = 0;
  bool get isPartial => canViewValues && missing > 0 && priced > 0;
  String get label => !canViewValues || (missing > 0 && priced == 0)
      ? '—'
      : NumberFormat.currency(
          locale: 'en_IN',
          symbol: '₹',
          decimalDigits: 0,
        ).format(total);
}

class _StoreValueCard extends StatelessWidget {
  const _StoreValueCard({
    required this.items,
    required this.category,
    required this.canViewValues,
    required this.accessLoading,
    this.onAccessRetry,
    this.plBalance,
  });
  final AsyncValue<StorePlBalance>? plBalance;
  final List<InventoryItem> items;
  final String category;
  final bool canViewValues, accessLoading;
  final VoidCallback? onAccessRetry;

  @override
  Widget build(BuildContext context) {
    final value = _StockValue(
      items,
      canViewValues: canViewValues,
      plBalance: plBalance,
    );
    final caption = accessLoading
        ? 'Loading Store permissions…'
        : onAccessRetry != null
        ? 'Store permissions could not be loaded.'
        : !canViewValues
        ? 'Prices are visible to the farm owner.'
        : value.missing > 0
        ? '${value.isPartial ? 'Known value · ' : ''}Prices unavailable for ${value.missing} ${value.missing == 1 ? 'product' : 'products'}.'
        : category == 'All'
        ? 'Across all categories'
        : '${_categoryLabel(category)} only';
    const numberStyle = TextStyle(
      fontSize: 24,
      height: 1.25,
      fontWeight: FontWeight.w700,
      color: InventoryPalette.blue,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final label = Text(
      category == 'All'
          ? 'Store value'
          : '${_categoryLabel(category)} stock value',
      style: const TextStyle(
        fontSize: 14,
        height: 1.5,
        fontWeight: FontWeight.w700,
        color: InventoryPalette.ink,
      ),
    );
    final note = Text(caption, style: StoreTypography.detail);
    final amount = Text(
      value.label,
      key: const ValueKey('warehouse-store-value'),
      style: numberStyle,
    );
    return Container(
      key: const ValueKey('warehouse-store-value-card'),
      padding: const EdgeInsets.only(top: 12, bottom: 18),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: InventoryPalette.line)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            text: TextSpan(
              text: value.label,
              style: DefaultTextStyle.of(context).style.merge(numberStyle),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final stacked =
              painter.width + MediaQuery.textScalerOf(context).scale(140) + 16 >
              constraints.maxWidth;
          painter.dispose();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stacked) ...[
                label,
                const SizedBox(height: 8),
                amount,
                const SizedBox(height: 6),
                note,
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 5), note],
                      ),
                    ),
                    const SizedBox(width: 16),
                    amount,
                  ],
                ),
              if (onAccessRetry != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('warehouse-retry-access'),
                    onPressed: onAccessRetry,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Retry'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _WarehouseStockControls extends StatelessWidget {
  const _WarehouseStockControls({
    required this.stacked,
    required this.gutter,
    required this.showOutOfStock,
    required this.onChanged,
  });
  final bool stacked, showOutOfStock;
  final double gutter;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    const title = Text('Your stock', style: StoreTypography.groupTitle);
    final control = Semantics(
      label: 'Show out of stock',
      enabled: true,
      toggled: showOutOfStock,
      onTap: () => onChanged(!showOutOfStock),
      child: ExcludeSemantics(
        child: InkWell(
          key: const ValueKey('warehouse-stock-visibility-control'),
          onTap: () => onChanged(!showOutOfStock),
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Flexible(
                  child: Text(
                    'Show out of stock',
                    style: StoreTypography.filterLabel,
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  key: const ValueKey('warehouse-show-out-of-stock'),
                  width: 48,
                  height: 48,
                  child: Center(
                    child: AnimatedContainer(
                      key: const ValueKey('warehouse-stock-visibility-track'),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      width: 44,
                      height: 20,
                      padding: const EdgeInsets.all(3),
                      alignment: showOutOfStock
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      decoration: BoxDecoration(
                        color: showOutOfStock
                            ? InventoryPalette.blue
                            : InventoryPalette.inputLine,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const SizedBox.square(
                        dimension: 14,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, const SizedBox(height: 8), control],
            )
          : Row(
              children: [
                title,
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: control,
                  ),
                ),
              ],
            ),
    );
  }
}
