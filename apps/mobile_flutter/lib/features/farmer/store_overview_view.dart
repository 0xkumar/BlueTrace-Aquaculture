import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/domain/store_pl_purchase.dart';
import 'inventory_design.dart';

String storeMoney(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
).format(value);

class StoreOverviewView extends StatelessWidget {
  const StoreOverviewView({
    super.key,
    required this.stock,
    this.plBalance = const AsyncData(
      StorePlBalance(purchasedPl: 0, bonusPl: 0),
    ),
    required this.monthlyConsumption,
    required this.onWarehouse,
    required this.onPurchaseHistory,
    required this.onWarehouseCategory,
    required this.onManage,
    required this.onRefresh,
    required this.onStockRetry,
  });
  final AsyncValue<List<InventoryItem>> stock;
  final AsyncValue<StorePlBalance> plBalance;
  final Widget monthlyConsumption;
  final ValueChanged<String> onWarehouseCategory;
  final VoidCallback onWarehouse, onPurchaseHistory, onManage, onStockRetry;
  final Future<void> Function() onRefresh;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: RefreshIndicator(
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _Section('In your Store', 'View Store', onWarehouse),
              stock.when(
                loading: () => const _StoreSkeleton(),
                error: (_, _) => _InlineError(
                  message: 'Store stock could not be loaded.',
                  onRetry: onStockRetry,
                ),
                data: (items) => _StorePanel(
                  child: _WarehouseSummary(
                    items: items,
                    plBalance: plBalance,
                    onCategory: onWarehouseCategory,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _PurchaseHistoryCard(onTap: onPurchaseHistory),
              const SizedBox(height: 20),
              monthlyConsumption,
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      StoreRecordAction(
        buttonKey: const ValueKey('store-add-record'),
        onPressed: onManage,
      ),
    ],
  );
}

class _PurchaseHistoryCard extends StatelessWidget {
  const _PurchaseHistoryCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AquaColors.brandSoft.withValues(alpha: .55),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: const BorderSide(color: AquaColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: const ValueKey('store-purchase-history'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.receipt_long_outlined,
                color: AquaColors.brand,
                size: 23,
              ),
            ),
            const SizedBox(width: 13),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Purchase history',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AquaColors.onBrandSoft,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'View purchases by date',
                    style: TextStyle(fontSize: 12, color: AquaColors.brand),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 22, color: AquaColors.brand),
          ],
        ),
      ),
    ),
  );
}

String cycleDate(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null ? '-' : DateFormat('d MMM yyyy').format(date);
}

class _StorePanel extends StatelessWidget {
  const _StorePanel({required this.child});
  final Color color = Colors.white;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(15),
    ),
    child: child,
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.action, this.onTap);
  final String title, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
        if (action.isNotEmpty)
          TextButton(
            onPressed: onTap,
            child: Text(action, style: const TextStyle(fontSize: 13)),
          ),
      ],
    ),
  );
}

class _WarehouseSummary extends StatelessWidget {
  const _WarehouseSummary({
    required this.items,
    required this.plBalance,
    required this.onCategory,
  });
  final List<InventoryItem> items;
  final AsyncValue<StorePlBalance> plBalance;
  final ValueChanged<String> onCategory;

  @override
  Widget build(BuildContext context) {
    final categories = [
      ...inventoryCategories.where((c) => c != 'Other'),
      'PL Purchase',
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            MediaQuery.textScalerOf(context).scale(14) > 18 &&
                constraints.maxWidth < 360
            ? 1
            : 2;
        return Column(
          children: [
            for (
              var offset = 0;
              offset < categories.length;
              offset += columns
            ) ...[
              if (offset > 0) const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < columns; column++) ...[
                      if (column > 0) const SizedBox(width: 10),
                      Expanded(
                        child: offset + column >= categories.length
                            ? const SizedBox.shrink()
                            : _WarehouseCategory(
                                category: categories[offset + column],
                                plBalance: plBalance,
                                onTap: () =>
                                    onCategory(categories[offset + column]),
                                items: items
                                    .where(
                                      (item) =>
                                          item.category ==
                                          categories[offset + column],
                                    )
                                    .toList(),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _WarehouseCategory extends StatelessWidget {
  const _WarehouseCategory({
    required this.category,
    required this.items,
    required this.plBalance,
    required this.onTap,
  });
  final String category;
  final List<InventoryItem> items;
  final AsyncValue<StorePlBalance> plBalance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quantities = <String, double>{};
    for (final item in items) {
      quantities[item.unit] = (quantities[item.unit] ?? 0) + item.remaining;
    }
    final units = quantities.keys.toList()..sort();
    final number = NumberFormat.decimalPattern('en_IN')
      ..maximumFractionDigits = 3;
    final icon = switch (category) {
      'Feed' => Icons.inventory_2_outlined,
      'Probiotics' => Icons.biotech_outlined,
      'Minerals' => Icons.grain_outlined,
      'Chemicals' => Icons.science_outlined,
      'Supplements' => Icons.medication_outlined,
      'PL Purchase' => Icons.set_meal_outlined,
      _ => Icons.widgets_outlined,
    };
    return Semantics(
      button: true,
      label: 'View $category stock',
      child: GestureDetector(
        key: ValueKey('store-warehouse-category-$category'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AquaColors.surfaceLow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AquaColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 19, color: AquaColors.brand),
              const SizedBox(height: 8),
              Text(
                category,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                category == 'PL Purchase'
                    ? plBalance.isLoading ||
                              plBalance.hasError ||
                              !plBalance.hasValue
                          ? '—'
                          : '${number.format(plBalance.requireValue.totalPl)} PL'
                    : units.isEmpty
                    ? '—'
                    : quantities.values.every((quantity) => quantity == 0)
                    ? '0 kgs'
                    : units
                          .map(
                            (unit) =>
                                '${number.format(quantities[unit])} $unit',
                          )
                          .join('\n'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                category == 'PL Purchase'
                    ? plBalance.isLoading
                          ? 'Loading PL…'
                          : plBalance.hasError
                          ? 'Balance unavailable'
                          : 'Available now'
                    : items.isEmpty
                    ? 'No stock added'
                    : 'Available now',
                style: const TextStyle(fontSize: 10, color: AquaColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoreSkeleton extends StatelessWidget {
  const _StoreSkeleton();
  @override
  Widget build(BuildContext context) => Container(
    height: 100,
    decoration: BoxDecoration(
      color: AquaColors.surfaceHigh,
      borderRadius: BorderRadius.circular(15),
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => _StorePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: const TextStyle(color: AquaColors.muted)),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
