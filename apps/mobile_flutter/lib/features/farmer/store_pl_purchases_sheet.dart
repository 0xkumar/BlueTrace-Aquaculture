import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/data/store_purchase_history_provider.dart';
import '../../core/domain/store_stock_history.dart';
import 'purchase_journal_detail.dart';
import 'purchase_journal_format.dart';
import 'store_edit_screen.dart' show storeEditHistoryProvider;

Future<void> showStorePlPurchases(
  BuildContext context, {
  required FarmChoice farm,
}) async {
  FocusScope.of(context).unfocus();
  final container = ProviderScope.containerOf(context, listen: false);
  container.invalidate(storePlBalanceProvider(farm.id));
  container.invalidate(storePlPurchaseHistoryProvider(farm.id));
  container.invalidate(storePlAvailablePurchasesProvider(farm.id));
  container.invalidate(storeEditHistoryProvider(farm.id));
  final purchase = await showModalBottomSheet<StoreStockAddition>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PlPurchasesSheet(farm: farm),
  );
  if (purchase != null && context.mounted) {
    await showPurchaseJournalDetail(context, purchase, farm: farm);
  }
}

double _remaining(StoreStockAddition row) =>
    (row.data['remaining_quantity'] as num?)?.toDouble() ?? 0;

class _PlPurchasesSheet extends ConsumerWidget {
  const _PlPurchasesSheet({required this.farm});
  final FarmChoice farm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balance = ref.watch(storePlBalanceProvider(farm.id));
    final available = ref.watch(storePlAvailablePurchasesProvider(farm.id));
    final access = ref.watch(storeAccessProvider(farm.id));
    final owner = access.asData?.value.canRemove == true;
    final rows = available.value
        ?.where((row) => _remaining(row).isFinite && _remaining(row) > 0)
        .toList();
    final remaining = rows?.fold<double>(
      0,
      (sum, row) => sum + _remaining(row),
    );
    void retryPurchases() {
      ref.invalidate(storePlBalanceProvider(farm.id));
      ref.invalidate(storePlPurchaseHistoryProvider(farm.id));
      ref.invalidate(storePlAvailablePurchasesProvider(farm.id));
    }

    return FractionallySizedBox(
      heightFactor: .62,
      child: SafeArea(
        key: const ValueKey('warehouse-pl-purchases-sheet'),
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
                        key: const ValueKey('warehouse-pl-purchases-close'),
                        tooltip: 'Close PL purchases',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, size: 20),
                        color: AquaColors.muted,
                      ),
                    ],
                  ),
                  const Text(
                    'Vannamei Pl',
                    style: TextStyle(
                      fontSize: 18,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: AquaColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'PL',
                    style: TextStyle(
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
                  retryPurchases();
                  ref.invalidate(storeAccessProvider(farm.id));
                  await Future.wait([
                    ref.read(storePlBalanceProvider(farm.id).future),
                    ref.read(storePlAvailablePurchasesProvider(farm.id).future),
                    ref.read(storeAccessProvider(farm.id).future),
                  ]).then<void>((_) {}, onError: (Object _, StackTrace _) {});
                },
                child: ListView(
                  key: const ValueKey('warehouse-pl-purchases-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  children: [
                    balance.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (_, _) => _Retry(
                        message: 'PL stock could not be loaded.',
                        onRetry: retryPurchases,
                      ),
                      data: (stock) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AquaColors.surfaceLow,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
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
                                  '${purchaseJournalQuantity(remaining ?? stock.totalPl)} PL',
                                  key: const ValueKey(
                                    'warehouse-pl-current-stock',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AquaColors.brand,
                                  ),
                                ),
                              ],
                            ),
                            if (owner) ...[
                              const SizedBox(height: 4),
                              Text(
                                stock.hasRemainingCost || stock.totalPl == 0
                                    ? 'Stock value: ${NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0).format(stock.totalPl == 0 ? 0 : double.parse(stock.remainingCost))}'
                                    : 'Stock value unavailable',
                                key: const ValueKey(
                                  'warehouse-pl-current-value',
                                ),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (access.hasError)
                      _Retry(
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
                        if (rows != null)
                          Text(
                            '${rows.length}',
                            key: const ValueKey('warehouse-pl-purchase-count'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AquaColors.muted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    available.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (_, _) => _Retry(
                        message: 'Remaining PL purchases could not be loaded.',
                        onRetry: retryPurchases,
                      ),
                      data: (_) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (rows!.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                'No purchases with stock remaining.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ),
                          for (final row in rows) ...[
                            _PurchaseCard(row: row, owner: owner),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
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
          ],
        ),
      ),
    );
  }
}

class _PurchaseCard extends StatelessWidget {
  const _PurchaseCard({required this.row, required this.owner});
  final StoreStockAddition row;
  final bool owner;

  String _money(String field) =>
      purchaseJournalMoney(num.tryParse(row.data[field]?.toString() ?? ''));

  @override
  Widget build(BuildContext context) => Container(
    key: ValueKey('warehouse-pl-purchase-${row.id}'),
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: AquaColors.line),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                row.purchaseDate == null
                    ? 'Date not recorded'
                    : DateFormat('d MMM yyyy').format(row.purchaseDate!),
                style: const TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${purchaseJournalQuantity(_remaining(row))} remaining',
                key: ValueKey('warehouse-pl-purchase-remaining-${row.id}'),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: AquaColors.brand,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          'Original : ${purchaseJournalQuantity((row.data['purchased_pl'] as num?) ?? 0)}',
          style: const TextStyle(fontSize: 12, height: 1.6),
        ),
        Text(
          'Bonus : ${purchaseJournalQuantity((row.data['bonus_pl'] as num?) ?? 0)}',
          style: const TextStyle(fontSize: 12, height: 1.6),
        ),
        if (owner)
          Text(
            'PL & Transport Cost : ${_money('total_price')} + ${_money('transportation_charges')}',
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: ValueKey('warehouse-pl-view-purchase-${row.id}'),
            onPressed: () => Navigator.of(context).pop(row),
            icon: const Icon(Icons.chevron_right, size: 16),
            iconAlignment: IconAlignment.end,
            label: const Text('View purchase'),
          ),
        ),
      ],
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        message,
        style: const TextStyle(
          fontSize: 12,
          height: 1.5,
          color: AquaColors.muted,
        ),
      ),
      TextButton(onPressed: onRetry, child: const Text('Retry')),
    ],
  );
}
