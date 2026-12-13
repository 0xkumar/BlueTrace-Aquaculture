import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/domain/store_edit_entry.dart';
import 'store_edit_screen.dart'
    show storeEditHistoryProvider, StoreEntryEditScreen, refreshStoreEdits;
import 'inventory_screen.dart' show inventoryError;
import 'package:uuid/uuid.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/store_stock_history.dart';
import 'purchase_journal_format.dart';
import 'store_purchase_management_screen.dart';

Future<void> showPurchaseJournalDetail(
  BuildContext context,
  StoreStockAddition row, {
  required FarmChoice farm,
}) async {
  FocusScope.of(context).unfocus();
  ProviderScope.containerOf(
    context,
    listen: false,
  ).invalidate(storeEditHistoryProvider(farm.id));
  final entry = await showModalBottomSheet<StoreEditEntry>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PurchaseJournalDetail(row: row, farm: farm),
  );
  if (entry == null || !context.mounted) return;
  await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => StoreEntryEditScreen(farm: farm, entry: entry),
    ),
  );
}

String _unitName(String unit, num amount) {
  final trimmed = unit.trim();
  if (amount != 1) return trimmed;
  return switch (trimmed.toLowerCase()) {
    'bags' => 'bag',
    'packs' => 'pack',
    'packets' => 'packet',
    'bottles' => 'bottle',
    'boxes' => 'box',
    'units' => 'unit',
    _ => trimmed,
  };
}

class _PurchaseJournalDetail extends ConsumerStatefulWidget {
  const _PurchaseJournalDetail({required this.row, required this.farm});
  final StoreStockAddition row;
  final FarmChoice farm;

  @override
  ConsumerState<_PurchaseJournalDetail> createState() =>
      _PurchaseJournalDetailState();
}

class _PurchaseJournalDetailState
    extends ConsumerState<_PurchaseJournalDetail> {
  StoreStockAddition get row => widget.row;
  FarmChoice get farm => widget.farm;
  bool deleting = false;
  String? deleteError, deletePayload, deleteRequest;

  Future<void> _deletePurchase(StoreEditEntry entry) async {
    if (deleting || !entry.canDelete) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Purchase?'),
        content: Text(
          'Remove this unused purchase of ${entry.name} from your Store?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('confirm-delete-purchase'),
            style: TextButton.styleFrom(foregroundColor: AquaColors.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete Purchase'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final payload = '${entry.kind}:${entry.id}:${entry.revision}';
    if (deletePayload != payload) {
      deletePayload = payload;
      deleteRequest = const Uuid().v4();
    }
    setState(() {
      deleting = true;
      deleteError = null;
    });
    try {
      if (entry.isPl) {
        await ref
            .read(storePlRepositoryProvider)
            .deletePurchase(
              farmId: farm.id,
              recordId: entry.id,
              expectedRevision: entry.revision,
              request: deleteRequest!,
            );
      } else {
        await ref
            .read(inventoryRepositoryProvider)
            .deletePurchase(
              farmId: farm.id,
              receiptId: entry.id,
              expectedRevision: entry.revision,
              request: deleteRequest!,
            );
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      refreshStoreEdits(ref, farm.id);
      setState(() => deleting = false);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Purchase deleted.')),
      );
    } catch (error) {
      if (!mounted) return;
      refreshStoreEdits(ref, farm.id);
      setState(() => deleteError = inventoryError(error));
    } finally {
      if (mounted) setState(() => deleting = false);
    }
  }

  Widget _editFooter(BuildContext context, WidgetRef ref) {
    final access = ref.watch(storeAccessProvider(farm.id));
    if (access.asData?.value.canAdd != true) return const SizedBox.shrink();
    final history = ref.watch(storeEditHistoryProvider(farm.id));
    return history.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      error: (_, _) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'Editing options could not be loaded.',
                style: TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
            ),
            TextButton(
              onPressed: () =>
                  ref.invalidate(storeEditHistoryProvider(farm.id)),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
      data: (entries) {
        final entry = entries
            .where(
              (entry) =>
                  entry.kind ==
                      (row.category == 'PL Purchase'
                          ? 'pl_purchase'
                          : 'purchase') &&
                  entry.id == row.id,
            )
            .firstOrNull;
        if (entry == null || (!entry.canEdit && !entry.canManage)) {
          return const SizedBox.shrink();
        }
        return DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AquaColors.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              children: [
                if (!entry.isPl && entry.canManage)
                  TextButton.icon(
                    key: const ValueKey('purchase-review-usage'),
                    onPressed: deleting
                        ? null
                        : () async {
                            final deleted = await Navigator.of(context)
                                .push<bool>(
                                  MaterialPageRoute<bool>(
                                    builder: (_) =>
                                        StorePurchaseManagementScreen(
                                          farm: farm,
                                          receiptId: entry.id,
                                          name: entry.name,
                                          unit: entry.unit,
                                        ),
                                  ),
                                );
                            if (context.mounted) {
                              refreshStoreEdits(ref, farm.id);
                              if (deleted == true) Navigator.of(context).pop();
                            }
                          },
                    icon: const Icon(Icons.list_alt),
                    label: const Text('Review usage & availability'),
                  ),
                if (entry.isPl && entry.data['protected'] == true) ...[
                  const Text(
                    'This PL purchase contributes to closed or nursery-transferred cycle history. Its details are protected.',
                  ),
                  TextButton(
                    onPressed: () => context.push('/farmer/farm-settings'),
                    child: const Text('Reset farm data for testing'),
                  ),
                ],
                Row(
                  children: [
                    if (entry.canDelete)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const ValueKey('purchase-detail-delete'),
                            style: TextButton.styleFrom(
                              foregroundColor: AquaColors.danger,
                            ),
                            onPressed: deleting
                                ? null
                                : () => _deletePurchase(entry),
                            child: Text(
                              deleting ? 'Deleting…' : 'Delete Purchase',
                            ),
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    if (entry.canEdit)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            key: const ValueKey('purchase-detail-edit'),
                            onPressed: deleting
                                ? null
                                : () => Navigator.of(context).pop(entry),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('Edit purchase'),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final date = row.purchaseDate;
    final inputQuantity = row.purchaseQuantity;
    final inputUnit = row.purchaseUnit;
    final total = row.totalPrice;
    final rate =
        total != null &&
            total.isFinite &&
            total >= 0 &&
            inputQuantity.isFinite &&
            inputQuantity > 0
        ? total / inputQuantity
        : null;
    final actor = row.actorName.trim();
    final isPl = row.category == 'PL Purchase';
    num? number(String key) {
      final value = row.data[key];
      return value is num ? value : num.tryParse(value?.toString() ?? '');
    }

    String plCount(String key) {
      final value = number(key);
      return value == null ? '—' : '${purchaseJournalQuantity(value)} PL';
    }

    return PopScope(
      canPop: !deleting,
      child: FractionallySizedBox(
        key: const ValueKey('purchase-detail-sheet'),
        heightFactor: .62,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('purchase-detail-scroll'),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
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
                            key: const ValueKey('purchase-detail-close'),
                            tooltip: 'Close purchase details',
                            onPressed: deleting
                                ? null
                                : () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close, size: 20),
                            color: AquaColors.muted,
                          ),
                        ],
                      ),
                      _DetailRow(
                        label: 'Product name',
                        value: purchaseJournalName(row),
                      ),
                      if (isPl) ...[
                        _DetailRow(
                          label: 'Purchased PL',
                          value: plCount('purchased_pl'),
                        ),
                        _DetailRow(
                          label: 'Bonus PL',
                          value: plCount('bonus_pl'),
                        ),
                        _DetailRow(
                          label: 'Total PL',
                          value: '${purchaseJournalQuantity(row.quantity)} PL',
                        ),
                        _DetailRow(
                          label: 'Price per purchased PL',
                          value: number('each_price') == null
                              ? '—'
                              : '₹${row.data['each_price']}',
                        ),
                        _DetailRow(
                          label: 'Total PL price',
                          value: purchaseJournalMoney(number('total_price')),
                        ),
                        _DetailRow(
                          label: 'Transportation charges',
                          value: purchaseJournalMoney(
                            number('transportation_charges'),
                          ),
                        ),
                        _DetailRow(
                          key: const ValueKey('purchase-detail-total'),
                          label: 'Total purchase cost',
                          value: purchaseJournalMoney(total),
                          emphasize: true,
                        ),
                      ] else ...[
                        _DetailRow(
                          label: 'Price per ${_unitName(inputUnit, 1)}',
                          value: purchaseJournalMoney(rate),
                        ),
                        _DetailRow(
                          label: 'Total units',
                          value:
                              '${purchaseJournalQuantity(inputQuantity)} ${_unitName(inputUnit, inputQuantity)}',
                        ),
                        _DetailRow(
                          key: const ValueKey('purchase-detail-total'),
                          label: 'Total purchase price',
                          value: purchaseJournalMoney(total),
                          emphasize: true,
                        ),
                      ],
                      _DetailRow(
                        label: 'Recorded on',
                        value: date == null
                            ? 'Date not recorded'
                            : DateFormat('d MMM yyyy').format(date),
                      ),
                      _DetailRow(
                        label: 'Recorded by',
                        value: actor.isEmpty ? 'Name not recorded' : actor,
                      ),
                      if (!isPl) ...[
                        const Divider(height: 1, color: AquaColors.line),
                        const SizedBox(height: 14),
                        const Text(
                          'Stock change',
                          style: TextStyle(
                            fontSize: 13,
                            color: AquaColors.muted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _StockMovement(row: row),
                      ],
                    ],
                  ),
                ),
              ),
              if (deleteError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Text(
                    deleteError!,
                    key: const ValueKey('purchase-detail-delete-error'),
                    style: const TextStyle(
                      color: AquaColors.danger,
                      fontSize: 13,
                    ),
                  ),
                ),
              _editFooter(context, ref),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    super.key,
    required this.label,
    required this.value,
    this.emphasize = false,
  });
  final String label, value;
  final bool emphasize;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Divider(height: 1, color: AquaColors.line),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labelText = Text(
              label,
              style: const TextStyle(fontSize: 13, color: AquaColors.muted),
            );
            final valueText = Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: emphasize ? FontWeight.w700 : FontWeight.w600,
                color: emphasize ? AquaColors.brandStrong : AquaColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            );
            if (constraints.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(13) > 19) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [labelText, const SizedBox(height: 5), valueText],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: labelText),
                const SizedBox(width: 12),
                Expanded(child: valueText),
              ],
            );
          },
        ),
      ),
    ],
  );
}

class _StockMovement extends StatelessWidget {
  const _StockMovement({required this.row});
  final StoreStockAddition row;
  String _balance(num? value) => value == null || !value.isFinite
      ? 'Not recorded'
      : '${purchaseJournalQuantity(value)} ${row.unit}';
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    decoration: BoxDecoration(
      color: AquaColors.surfaceLow,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (row.previousQuantity?.isFinite == true &&
                row.quantityAfter?.isFinite == true) ...[
              _StockValue(
                label: 'Available before',
                value: _balance(row.previousQuantity),
              ),
              const Text(
                '+',
                style: TextStyle(fontSize: 16, color: AquaColors.muted),
              ),
            ],
            _StockValue(label: 'Added', value: _balance(row.quantity)),
            if (row.previousQuantity?.isFinite == true &&
                row.quantityAfter?.isFinite == true) ...[
              const Text(
                '=',
                style: TextStyle(fontSize: 16, color: AquaColors.muted),
              ),
              _StockValue(
                label: 'Final quantity',
                value: _balance(row.quantityAfter),
              ),
            ],
          ],
        ),
        if (row.previousQuantity?.isFinite != true ||
            row.quantityAfter?.isFinite != true) ...[
          const SizedBox(height: 8),
          const Text(
            'Before and after stock balances are unavailable for this purchase.',
            key: ValueKey('purchase-legacy-balances'),
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AquaColors.muted,
            ),
          ),
        ],
      ],
    ),
  );
}

class _StockValue extends StatelessWidget {
  const _StockValue({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 11, color: AquaColors.muted),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AquaColors.ink,
        ),
      ),
    ],
  );
}
