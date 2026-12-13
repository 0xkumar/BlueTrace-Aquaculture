import '../../core/widgets/session_draft.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/data/inventory_repository.dart';
import '../../core/data/pond_cycle_history_repository.dart';
import '../../core/data/pond_expenses_repository.dart';
import '../../core/data/pond_overview_repository.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import '../../core/data/store_purchase_history_provider.dart';
import '../../core/data/store_record_dates_provider.dart';
import '../../core/domain/store_edit_entry.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'compact_record_controls.dart';
import 'inventory_design.dart';
import 'farmer_screens.dart'
    show
        pondHistoryProvider,
        pondInsightsProvider,
        farmOverviewProvider,
        pondsProvider;
import 'inventory_screen.dart' show inventoryError, InventoryManageItemScreen;
import '../../core/widgets/form_control_design.dart';

final storeEditHistoryProvider = FutureProvider.autoDispose
    .family<List<StoreEditEntry>, String>((ref, farm) async {
      final inventory = ref.watch(inventoryRepositoryProvider);
      final pl = ref.watch(storePlRepositoryProvider);
      final lists = await Future.wait([
        inventory.editHistory(farm),
        if (inventory.demo) pl.editHistory(farm),
      ]);
      final entries = lists.expand((rows) => rows).toList();
      entries.sort((a, b) {
        final day = (b.recordDate ?? DateTime(1970)).compareTo(
          a.recordDate ?? DateTime(1970),
        );
        return day != 0
            ? day
            : (b.createdAt ?? b.recordDate ?? DateTime(1970)).compareTo(
                a.createdAt ?? a.recordDate ?? DateTime(1970),
              );
      });
      return entries;
    });

void refreshStoreEdits(WidgetRef ref, String farm) {
  ref.invalidate(storeRecordDatesProvider);
  ref.invalidate(storeEditHistoryProvider(farm));
  ref.invalidate(inventoryStockProvider(farm));
  ref.invalidate(storeStockHistoryProvider(farm));
  ref.invalidate(storePlBalanceProvider(farm));
  ref.invalidate(storePlPurchaseHistoryProvider(farm));
  ref.invalidate(inventoryPondUsageProvider(farm));
  ref.invalidate(inventoryCropUsageProvider);
  ref.invalidate(storeCropReportProvider);
  ref.read(storeConsumptionRevisionProvider.notifier).changed();
  ref.invalidate(storeBatchUsageProvider(farm));
  // A purchase can supply several ponds, including costs carried by shifting.
  ref.invalidate(pondHistoryProvider);
  ref.invalidate(pondInsightsProvider);
  ref.invalidate(farmOverviewProvider);
  ref.invalidate(pondsProvider);
  ref.invalidate(pondExpensesProvider);
  ref.invalidate(pondCycleHistoryProvider);
  ref.invalidate(pondCyclesProvider);
}

String _quantity(num value, String unit) => '${inventoryNumber(value)} $unit';

class StoreEditHistoryScreen extends ConsumerStatefulWidget {
  const StoreEditHistoryScreen({super.key, required this.farm});
  final FarmChoice farm;

  @override
  ConsumerState<StoreEditHistoryScreen> createState() =>
      _StoreEditHistoryScreenState();
}

class _StoreEditHistoryScreenState extends ConsumerState<StoreEditHistoryScreen>
    with SessionDraftMixin<StoreEditHistoryScreen> {
  @override
  String get sessionDraftKey => 'store/edit/search/${widget.farm.id}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'draftSearch': draftSearch,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'search',
      () => search,
      (value) => search = value,
    ),
    SessionDraftValue<String>(
      'category',
      () => category,
      (value) => category = value,
    ),
  ];

  final draftSearch = TextEditingController();

  String category = 'All';
  String search = '';

  @override
  void dispose() {
    draftSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(storeEditHistoryProvider(widget.farm.id));
    return InventoryPage(
      title: 'Edit Store entries',
      subtitle: widget.farm.name,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                TextField(
                  controller: draftSearch,
                  key: const ValueKey('store-edit-search'),
                  style: CompactRecordControls.value,
                  decoration: FormControlDesign.search(
                    CompactRecordControls.input(
                      'Search saved products',
                    ).copyWith(prefixIcon: const Icon(Icons.search, size: 20)),
                  ),
                  onChanged: (value) => setState(() => search = value),
                ),
                const SizedBox(height: 10),
                AquaDropdownFormField<String>(
                  initialValue: category,
                  decoration: CompactRecordControls.input('Category'),
                  style: CompactRecordControls.value,
                  items: [
                    for (final value in [
                      'All',
                      'PL Purchase',
                      ...inventoryCategories,
                    ])
                      DropdownMenuItem(value: value, child: Text(value)),
                  ],
                  onChanged: (value) => setState(() => category = value!),
                ),
              ],
            ),
          ),
          Expanded(
            child: history.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(inventoryError(error)),
                      TextButton(
                        onPressed: () => ref.invalidate(
                          storeEditHistoryProvider(widget.farm.id),
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (all) {
                final rows = all
                    .where(
                      (entry) =>
                          !entry.removing &&
                          (category == 'All' || entry.category == category) &&
                          '${entry.name} ${entry.category}'
                              .toLowerCase()
                              .contains(search.trim().toLowerCase()),
                    )
                    .toList();
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(storeEditHistoryProvider(widget.farm.id));
                    await ref.read(
                      storeEditHistoryProvider(widget.farm.id).future,
                    );
                  },
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: rows.isEmpty ? 1 : rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (rows.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.only(top: 40),
                          child: Text(
                            'No saved Store entries match your selection.',
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      final entry = rows[index];
                      return Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          key: ValueKey('store-edit-entry-${entry.id}'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          title: Text(
                            entry.name,
                            style: CompactRecordControls.label,
                          ),
                          subtitle: Text(
                            'Added · '
                            '${_quantity(entry.purchaseQuantity, entry.purchaseUnit)}\n'
                            '${entry.recordDate == null ? 'Date not recorded' : DateFormat('d MMM yyyy').format(entry.recordDate!)}'
                            '${entry.canEdit ? '' : '\n${entry.isPl && entry.data['crop_linked'] == true ? 'Edit this stocking from its pond cycle.' : 'Editing is not available for your role.'}'}',
                            style: const TextStyle(fontSize: 12, height: 1.6),
                          ),
                          trailing: entry.canEdit
                              ? const Icon(Icons.edit_outlined, size: 20)
                              : const Icon(Icons.lock_outline, size: 18),
                          onTap: !entry.canEdit
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => StoreEntryEditScreen(
                                      farm: widget.farm,
                                      entry: entry,
                                    ),
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Purchase history uses the same category form as Add a Store Record.
class StoreEntryEditScreen extends StatelessWidget {
  const StoreEntryEditScreen({
    super.key,
    required this.farm,
    required this.entry,
  });

  final FarmChoice farm;
  final StoreEditEntry entry;

  @override
  Widget build(BuildContext context) {
    if (entry.removing) {
      return InventoryPage(
        title: 'Edit purchase',
        subtitle: farm.name,
        child: const Center(
          child: Text('Stock removals are no longer available.'),
        ),
      );
    }
    return InventoryManageItemScreen(
      farm: farm,
      initialCategory: entry.isPl ? 'PL Purchase' : entry.category,
      editingEntry: entry,
    );
  }
}
