import '../../core/widgets/session_draft.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/widgets/grouped_records_style.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/store_purchase_history_provider.dart';
import '../../core/data/seed_repository.dart';
import '../../core/domain/purchase_history_period.dart';
import '../../core/domain/store_stock_history.dart';
import 'inventory_design.dart';
import 'store_edit_screen.dart';
import 'purchase_journal_format.dart';
import 'purchase_ledger_widgets.dart';
import 'store_typography.dart';
import '../../core/widgets/form_control_design.dart';

class StoreStockHistoryScreen extends ConsumerStatefulWidget {
  const StoreStockHistoryScreen({super.key, required this.farm});
  final FarmChoice farm;

  @override
  ConsumerState<StoreStockHistoryScreen> createState() =>
      _StoreStockHistoryScreenState();
}

class _StoreStockHistoryScreenState
    extends ConsumerState<StoreStockHistoryScreen>
    with SessionDraftMixin<StoreStockHistoryScreen> {
  @override
  String get sessionDraftKey => 'store/history/${widget.farm.id}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'search': search,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<DateTime?>(
      'selectedDate',
      () => selectedDate,
      (value) => selectedDate = value,
    ),
    SessionDraftValue<PurchaseHistoryPeriod>(
      'selectedPeriod',
      () => selectedPeriod,
      (value) => selectedPeriod = value,
    ),
    SessionDraftValue<String>(
      'selectedCategory',
      () => selectedCategory,
      (value) => selectedCategory = value,
    ),
  ];

  final search = TextEditingController();
  final ledgerScroll = ScrollController();
  DateTime? selectedDate;
  PurchaseHistoryPeriod selectedPeriod = PurchaseHistoryPeriod.all;
  String selectedCategory = 'All';

  @override
  void dispose() {
    search.dispose();
    ledgerScroll.dispose();
    super.dispose();
  }

  void _updateFilters(VoidCallback update) {
    setState(update);
    if (ledgerScroll.hasClients) ledgerScroll.jumpTo(0);
  }

  Future<void> _chooseDate(
    Set<DateTime> purchaseDays,
    DateTime initialDate,
  ) async {
    FocusScope.of(context).unfocus();
    var month = DateTime(initialDate.year, initialDate.month);
    final choice = await showDialog<({DateTime? date})>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        backgroundColor: Colors.white,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 336),
          child: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, updateCalendar) => _PurchaseCalendar(
                month: month,
                selectedDate: selectedDate,
                purchaseDays: purchaseDays,
                onMonthChanged: (value) => updateCalendar(() => month = value),
                onDateSelected: (value) =>
                    Navigator.of(dialogContext).pop((date: value)),
                onClear: () => Navigator.of(dialogContext).pop((date: null)),
              ),
            ),
          ),
        ),
      ),
    );
    if (choice != null && mounted) {
      _updateFilters(() {
        selectedDate = choice.date;
        selectedPeriod = choice.date == null
            ? PurchaseHistoryPeriod.all
            : PurchaseHistoryPeriod.customDate;
      });
    }
  }

  void _clearFilters() => _updateFilters(() {
    selectedDate = null;
    selectedPeriod = PurchaseHistoryPeriod.all;
    selectedCategory = 'All';
    search.clear();
  });

  void _reloadHistory() {
    ref.invalidate(storeStockHistoryProvider(widget.farm.id));
    ref.invalidate(storePlPurchaseHistoryProvider(widget.farm.id));
    ref.invalidate(storePurchaseHistoryProvider(widget.farm.id));
  }

  Widget _ledger(List<StoreStockAddition> rows) {
    final provider = storePurchaseHistoryProvider(widget.farm.id);
    final purchaseDays = rows
        .map((row) => row.purchaseDate)
        .whereType<DateTime>()
        .toSet();
    final dates = purchaseDays.toList()..sort();
    final initialDate = dates.lastOrNull ?? DateTime.now();
    // Purchases use the farm-local day, including on devices in another zone.
    final today = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    final date = selectedPeriod.startDate(today, customDate: selectedDate);
    final query = search.text.trim().toLowerCase();
    final visible =
        rows.where((row) {
          final matchesCategory =
              selectedCategory == 'All' || row.category == selectedCategory;
          final matchesQuery =
              row.matches(query, 'All') ||
              purchaseJournalName(row).toLowerCase().contains(query);
          return matchesCategory &&
              matchesQuery &&
              (date == null ||
                  (row.purchaseDate != null &&
                      !row.purchaseDate!.isBefore(date)));
        }).toList()..sort((a, b) {
          final byDate = (b.purchaseDate ?? DateTime(1)).compareTo(
            a.purchaseDate ?? DateTime(1),
          );
          if (byDate != 0) return byDate;
          final byTime = (b.addedAt ?? DateTime(1)).compareTo(
            a.addedAt ?? DateTime(1),
          );
          return byTime != 0 ? byTime : a.id.compareTo(b.id);
        });
    final groups = <DateTime?, List<StoreStockAddition>>{};
    for (final row in visible) {
      (groups[row.purchaseDate] ??= []).add(row);
    }
    final hasFilters =
        date != null || selectedCategory != 'All' || query.isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: PurchaseLedgerFilters(
            date: date,
            period: selectedPeriod,
            category: selectedCategory,
            onPeriodChanged: (period) {
              FocusScope.of(context).unfocus();
              if (period == PurchaseHistoryPeriod.customDate) {
                _chooseDate(purchaseDays, selectedDate ?? initialDate);
              } else {
                _updateFilters(() {
                  selectedPeriod = period;
                  selectedDate = null;
                });
              }
            },
            onCategoryChanged: (value) {
              FocusScope.of(context).unfocus();
              _updateFilters(() => selectedCategory = value);
            },
            onClearDate: () => _updateFilters(() {
              selectedDate = null;
              selectedPeriod = PurchaseHistoryPeriod.all;
            }),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              _reloadHistory();
              await ref.read(provider.future);
            },
            child: ListView(
              key: const ValueKey('purchase-journal-list'),
              controller: ledgerScroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                if (visible.isEmpty)
                  PurchaseLedgerEmpty(
                    message: rows.isEmpty
                        ? 'No purchases yet.'
                        : date != null
                        ? query.isEmpty && selectedCategory == 'All'
                              ? 'No purchases on or after ${DateFormat('d MMM yyyy').format(date)}.'
                              : 'No matching purchases on or after ${DateFormat('d MMM yyyy').format(date)}.'
                        : 'No purchases match your search.',
                    canClearFilters: hasFilters,
                    onClearFilters: _clearFilters,
                  ),
                for (final group in groups.entries) ...[
                  PurchaseLedgerDayGroup(
                    farm: widget.farm,
                    date: group.key,
                    rows: group.value,
                  ),
                  const SizedBox(height: GroupedRecordsStyle.gap),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = storePurchaseHistoryProvider(widget.farm.id);
    final history = ref.watch(provider);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
    void editPurchases() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StoreEditHistoryScreen(farm: widget.farm),
      ),
    );
    return InventoryPage(
      title: 'Purchase history',
      backgroundColor: GroupedRecordsStyle.canvas,
      subtitle: widget.farm.name,
      actions: [
        if (largeText)
          IconButton(
            key: const ValueKey('edit-store-entries'),
            tooltip: 'Edit purchases',
            onPressed: editPurchases,
            icon: const Icon(Icons.edit_outlined),
          )
        else
          TextButton.icon(
            key: const ValueKey('edit-store-entries'),
            onPressed: editPurchases,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
          ),
        const SizedBox(width: 8),
      ],
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: TextField(
                  key: const ValueKey('stock-history-search'),
                  controller: search,
                  onChanged: (_) => _updateFilters(() {}),
                  style: StoreTypography.filterLabel,
                  decoration: FormControlDesign.search(
                    InputDecoration(
                      prefixIcon: const Icon(Icons.search, size: 21),
                      hintText: 'Search product or brand',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      suffixIconConstraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => _updateFilters(search.clear),
                              icon: const Icon(Icons.close, size: 19),
                            ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: history.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, _) => Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            error is FormatException
                                ? error.message.toString()
                                : 'Purchase history could not be loaded. Please try again.',
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: _reloadHistory,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: _ledger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PurchaseCalendar extends StatelessWidget {
  const _PurchaseCalendar({
    required this.month,
    required this.selectedDate,
    required this.purchaseDays,
    required this.onMonthChanged,
    required this.onDateSelected,
    required this.onClear,
  });

  final DateTime month;
  final DateTime? selectedDate;
  final Set<DateTime> purchaseDays;
  final ValueChanged<DateTime> onMonthChanged, onDateSelected;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final firstWeekday = localizations.firstDayOfWeekIndex;
    final offset = (month.weekday % 7 - firstWeekday + 7) % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final cellCount = ((offset + days + 6) ~/ 7) * 7;
    return Container(
      key: const ValueKey('purchase-calendar'),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AquaColors.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: month.year <= 1 && month.month == 1
                    ? null
                    : () =>
                          onMonthChanged(DateTime(month.year, month.month - 1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  DateFormat.yMMMM().format(month),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: month.year >= 9999 && month.month == 12
                    ? null
                    : () =>
                          onMonthChanged(DateTime(month.year, month.month + 1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      localizations.narrowWeekdays[(firstWeekday + i) % 7],
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AquaColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 44,
            ),
            itemCount: cellCount,
            itemBuilder: (context, index) {
              final number = index - offset + 1;
              if (number < 1 || number > days) return const SizedBox();
              final date = DateTime(month.year, month.month, number);
              final hasPurchases = purchaseDays.contains(date);
              final selected = date == selectedDate;
              final ink = selected ? Colors.white : AquaColors.ink;
              return Semantics(
                key: ValueKey('purchase-date-${seedDate(date)}'),
                button: true,
                selected: selected,
                label:
                    '${DateFormat.yMMMMEEEEd().format(date)}, '
                    '${hasPurchases ? 'has purchases' : 'no purchases'}',
                excludeSemantics: true,
                onTap: () => onDateSelected(date),
                child: InkResponse(
                  onTap: () => onDateSelected(date),
                  radius: 22,
                  child: Center(
                    child: Container(
                      width: 38,
                      height: 40,
                      decoration: BoxDecoration(
                        color: selected ? AquaColors.brand : null,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$number',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.2,
                                color: ink,
                                fontWeight: selected || hasPurchases
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            width: 4,
                            height: 4,
                            child: hasPurchases
                                ? DecoratedBox(
                                    key: ValueKey(
                                      'purchase-date-dot-${seedDate(date)}',
                                    ),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: selected
                                          ? Colors.white
                                          : AquaColors.brand,
                                    ),
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    color: AquaColors.brand,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(width: 5, height: 5),
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Purchase dates',
                    style: TextStyle(fontSize: 12, color: AquaColors.muted),
                  ),
                ),
                TextButton(
                  key: const ValueKey('purchase-history-all-dates'),
                  onPressed: onClear,
                  child: const Text('All dates'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
