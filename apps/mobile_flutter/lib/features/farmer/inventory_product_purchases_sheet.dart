import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/store_edit_entry.dart';
import '../../core/domain/store_stock_history.dart';
import 'inventory_product_stock_view.dart';
import 'purchase_journal_detail.dart';
import 'purchase_journal_format.dart';
import 'store_edit_screen.dart'
    show storeEditHistoryProvider, refreshStoreEdits;

/// Shows only receipts that still supply this exact warehouse product.
Future<void> showInventoryProductPurchases(
  BuildContext context, {
  required FarmChoice farm,
  required InventoryItem item,
}) async {
  FocusScope.of(context).unfocus();
  // Pond usage changes receipt balances without changing the original purchase
  // history. Never reopen a cached list as if those balances were still current.
  final container = ProviderScope.containerOf(context, listen: false);
  container.invalidate(inventoryStockProvider(farm.id));
  container.invalidate(storeStockHistoryProvider(farm.id));
  container.invalidate(storeEditHistoryProvider(farm.id));
  final action = await showModalBottomSheet<StoreStockAddition>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ProductPurchasesSheet(farm: farm, initialItem: item),
  );
  if (action == null || !context.mounted) return;
  // Reuse the same receipt, details popup and edit route as Purchase History.
  await showPurchaseJournalDetail(context, action, farm: farm);
}

class _RemainingPurchase {
  const _RemainingPurchase(this.purchase, this.balance);
  final StoreStockAddition purchase;
  final StoreEditEntry balance;
  double get remaining => balance.remaining!;
}

bool _validBalance(StoreEditEntry? entry) {
  final remaining = entry?.remaining;
  return remaining != null &&
      remaining.isFinite &&
      remaining >= 0 &&
      entry!.quantity.isFinite &&
      remaining <= entry.quantity + .0000001;
}

int _fifoOrder(_RemainingPurchase a, _RemainingPurchase b) {
  final time = (a.purchase.addedAt ?? a.balance.createdAt ?? DateTime(1))
      .compareTo(b.purchase.addedAt ?? b.balance.createdAt ?? DateTime(1));
  if (time != 0) return time;
  final aSequence = a.purchase.data['fifo_sequence'] as num?;
  final bSequence = b.purchase.data['fifo_sequence'] as num?;
  if (aSequence != null && bSequence != null) {
    final sequence = aSequence.compareTo(bSequence);
    if (sequence != 0) return sequence;
  }
  return a.purchase.id.compareTo(b.purchase.id);
}

class _ProductPurchasesSheet extends ConsumerWidget {
  const _ProductPurchasesSheet({required this.farm, required this.initialItem});
  final FarmChoice farm;
  final InventoryItem initialItem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(inventoryStockProvider(farm.id));
    final access = ref.watch(storeAccessProvider(farm.id));
    final history = ref.watch(storeStockHistoryProvider(farm.id));
    // This endpoint exposes remaining quantities to every farm member. Its edit
    // permission flags must not restrict who can read their available stock.
    final balances = ref.watch(storeEditHistoryProvider(farm.id));
    final currentItem = stock.asData?.value
        .where((item) => item.id == initialItem.id)
        .firstOrNull;
    final item = currentItem ?? initialItem;
    final package = stockPackageDescription(item);
    final owner = access.asData?.value.canRemove == true;
    final loading = history.isLoading || balances.isLoading;
    final failed = history.hasError || balances.hasError;
    final ready = !loading && !failed && history.hasValue && balances.hasValue;
    final purchases = history.asData?.value
        .where((row) => row.data['product_id'] == item.id)
        .toList();
    final byId = <String, StoreEditEntry>{
      for (final entry in balances.asData?.value ?? const <StoreEditEntry>[])
        if (entry.kind == 'purchase' && entry.productId == item.id)
          entry.id: entry,
    };
    final rows = <_RemainingPurchase>[];
    var unknownBalances = false;
    if (ready) {
      final ids = <String>{};
      for (final purchase in purchases!) {
        ids.add(purchase.id);
        final balance = byId[purchase.id];
        if (!_validBalance(balance)) {
          unknownBalances = true;
        } else if (balance!.remaining! > 0) {
          rows.add(_RemainingPurchase(purchase, balance));
        }
      }
      // A freshly added receipt can race the two read requests. Do not silently
      // report an empty or complete list when its original details are missing.
      unknownBalances |= byId.values.any(
        (entry) =>
            !_validBalance(entry) ||
            (entry.remaining! > 0 && !ids.contains(entry.id)),
      );
      rows.sort(_fifoOrder);
    }
    // The stock and receipt RPCs can finish on either side of a pond save.
    // Render the header and cards from the same confirmed receipt snapshot so
    // they cannot disagree about how much stock remains.
    final availableRemaining = ready && !unknownBalances
        ? byId.values.fold<double>(
            0,
            (sum, entry) => sum + (entry.usageBlocked ? 0 : entry.remaining!),
          )
        : item.available;
    void retryPurchases() {
      ref.invalidate(storeStockHistoryProvider(farm.id));
      ref.invalidate(storeEditHistoryProvider(farm.id));
    }

    return FractionallySizedBox(
      // Keep the familiar sheet size, with room for larger text and short views.
      heightFactor:
          MediaQuery.textScalerOf(context).scale(14) > 20 ||
              MediaQuery.sizeOf(context).height < 650
          ? .9
          : .62,
      child: SafeArea(
        key: const ValueKey('warehouse-product-purchases-sheet'),
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 48),
                      Expanded(
                        child: Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: const Color(0xFFBDCDCB),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey(
                          'warehouse-product-purchases-close',
                        ),
                        tooltip: 'Close product purchases',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, size: 20),
                        color: AquaColors.muted,
                      ),
                    ],
                  ),
                  Text(
                    stockProductName(item),
                    style: const TextStyle(
                      fontSize: 18,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: AquaColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    package == item.category
                        ? item.category
                        : '${item.category} · $package',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.5,
                      color: AquaColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(inventoryStockProvider(farm.id));
                  ref.invalidate(storeAccessProvider(farm.id));
                  retryPurchases();
                  await Future.wait([
                    ref.read(inventoryStockProvider(farm.id).future),
                    ref.read(storeAccessProvider(farm.id).future),
                    ref.read(storeStockHistoryProvider(farm.id).future),
                    ref.read(storeEditHistoryProvider(farm.id).future),
                  ]).then<void>((_) {}, onError: (Object _, StackTrace _) {});
                },
                child: ListView(
                  key: const ValueKey('warehouse-product-purchases-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AquaColors.surfaceLow,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 3,
                        children: [
                          const Text(
                            'Available stock',
                            style: TextStyle(
                              fontSize: 12,
                              color: AquaColors.muted,
                            ),
                          ),
                          Text(
                            '${stockDisplayNumber(availableRemaining)} ${item.unit}',
                            key: const ValueKey(
                              'warehouse-product-current-stock',
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AquaColors.brand,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (stock.hasError)
                      _RetryNotice(
                        message: 'Current stock could not be refreshed.',
                        onRetry: () =>
                            ref.invalidate(inventoryStockProvider(farm.id)),
                      ),
                    if (access.hasError)
                      _RetryNotice(
                        message: 'Store permissions could not be loaded.',
                        onRetry: () =>
                            ref.invalidate(storeAccessProvider(farm.id)),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Available Purchases',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (ready && !unknownBalances)
                          Text(
                            '${rows.length}',
                            key: const ValueKey(
                              'warehouse-product-purchase-count',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AquaColors.muted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (loading)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (failed)
                      _RetryNotice(
                        message: 'Purchases could not be loaded.',
                        onRetry: retryPurchases,
                      )
                    else if (ready) ...[
                      if (unknownBalances)
                        _RetryNotice(
                          message:
                              'Some remaining purchase quantities are unavailable.',
                          onRetry: retryPurchases,
                        ),
                      if (rows.isEmpty && !unknownBalances)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No purchases with stock remaining.',
                            key: ValueKey('warehouse-product-purchases-empty'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AquaColors.muted,
                            ),
                          ),
                        ),
                      for (final row in rows) ...[
                        _PurchaseCard(
                          row: row.purchase,
                          remaining: row.remaining,
                          canViewPrices: owner,
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                    if (access.hasValue && !owner)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'Purchase prices are visible to the farm owner.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AquaColors.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (owner)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextButton.icon(
                  key: const ValueKey('store-retire-variant'),
                  icon: Icon(
                    item.isRetired ? Icons.restore : Icons.inventory_2_outlined,
                  ),
                  label: Text(
                    item.isRetired
                        ? 'Restore pack option for purchases'
                        : 'Retire pack option from new purchases',
                  ),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(
                          item.isRetired
                              ? 'Restore pack option?'
                              : 'Retire pack option?',
                        ),
                        content: const Text(
                          'Existing purchases, stock and pond history are kept. This changes whether the pack option can be used for new purchases.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true || !context.mounted) return;
                    try {
                      await ref
                          .read(inventoryRepositoryProvider)
                          .setVariantRetired(
                            farmId: farm.id,
                            productId: item.id,
                            retired: !item.isRetired,
                          );
                      if (context.mounted) {
                        refreshStoreEdits(ref, farm.id);
                        Navigator.pop(context);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
                      }
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _singularUnit(String unit) => switch (unit.trim().toLowerCase()) {
  'bags' => 'bag',
  'packets' => 'packet',
  'bottles' => 'bottle',
  'boxes' => 'box',
  'units' => 'unit',
  _ => unit.trim(),
};

class _PurchaseCard extends StatelessWidget {
  const _PurchaseCard({
    required this.row,
    required this.remaining,
    required this.canViewPrices,
  });
  final StoreStockAddition row;
  final double remaining;
  final bool canViewPrices;

  @override
  Widget build(BuildContext context) {
    final date = row.purchaseDate;
    final total = row.totalPrice;
    final rate =
        total != null &&
            total.isFinite &&
            total >= 0 &&
            row.purchaseQuantity.isFinite &&
            row.purchaseQuantity > 0
        ? total / row.purchaseQuantity
        : null;
    return Container(
      key: ValueKey('warehouse-product-purchase-${row.id}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AquaColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                date == null
                    ? 'Date not recorded'
                    : DateFormat('d MMM yyyy').format(date),
                style: const TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
              Text(
                '${purchaseJournalQuantity(remaining)} ${row.unit} remaining',
                key: ValueKey('warehouse-purchase-remaining-${row.id}'),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: AquaColors.brand,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                'Purchased ${purchaseJournalQuantity(row.purchaseQuantity)} ${row.purchaseUnit}',
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: AquaColors.muted,
                ),
              ),
              if (canViewPrices)
                Text(
                  rate == null
                      ? 'Price not recorded'
                      : '${purchaseJournalMoney(rate)} / ${_singularUnit(row.purchaseUnit)}',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: AquaColors.brand,
                  ),
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: ValueKey('warehouse-view-purchase-${row.id}'),
              style: TextButton.styleFrom(
                textStyle: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontSize: 12),
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
              ),
              onPressed: () {
                final purchase = canViewPrices
                    ? row
                    : StoreStockAddition({
                        ...row.data,
                        'total_cost': null,
                        'cost': null,
                      });
                Navigator.of(context).pop(purchase);
              },
              icon: const Icon(Icons.chevron_right, size: 16),
              iconAlignment: IconAlignment.end,
              label: const Text('View purchase'),
            ),
          ),
        ],
      ),
    );
  }
}

class _RetryNotice extends StatelessWidget {
  const _RetryNotice({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          message,
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
            color: AquaColors.muted,
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: onRetry, child: const Text('Retry')),
        ),
      ],
    ),
  );
}
