import '../../core/data/farm_workspace.dart';
import '../../core/widgets/session_draft.dart';
import 'dart:convert';

import '../../core/widgets/aqua_dropdown.dart';
import '../../core/widgets/inline_manual_input.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/widgets/role_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/data/inventory_repository.dart';
import '../../core/data/store_record_dates_provider.dart';
import '../../core/widgets/store_record_date_picker.dart';
import '../../core/data/seed_repository.dart';
import '../../core/data/store_pl_repository.dart';
import 'inventory_design.dart';
import 'record_form_design.dart';
import 'record_form_focus.dart';
import 'compact_record_controls.dart';
import '../../core/domain/store_feed_catalog.dart';
import '../../core/domain/store_edit_entry.dart';
import '../../core/domain/store_purchase_price.dart';
import '../../core/domain/store_purchase_package.dart';
import '../../core/domain/store_repeat_purchase.dart';
import '../../core/domain/store_product_name.dart';
import '../../core/domain/store_product_visibility.dart';
import '../../core/data/local_store_brands_repository.dart';
import 'inventory_stock_view.dart';
import 'inventory_product_purchases_sheet.dart';
import 'store_monthly_consumption_view.dart';
import 'store_overview_view.dart';
import 'store_stock_history_screen.dart';
import 'store_activity_screen.dart';
import 'store_pl_purchase_form.dart';
import 'store_pl_purchases_sheet.dart';
import '../../core/data/store_purchase_history_provider.dart';
import 'store_product_name_field.dart';
import 'store_product_entry_choice.dart';
import 'store_record_category_field.dart';
import 'store_edit_screen.dart';
import '../../app/theme.dart';

String inventoryError(Object error) {
  final message = error is PostgrestException
      ? error.code == 'PGRST202'
            ? 'Store needs a backend update. Please contact support.'
            : error.message
      : error is FormatException
      ? error.message.toString()
      : 'Could not load Store. Please try again.';
  return message.replaceAll(
    RegExp(r'\binventory\b', caseSensitive: false),
    'Store',
  );
}

String _money(num value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
).format(value);

class InventorySourcePicker extends ConsumerWidget {
  const InventorySourcePicker({
    super.key,
    required this.farmId,
    required this.feed,
    required this.fromInventory,
    required this.selectedId,
    required this.onSourceChanged,
    required this.onSelected,
    this.enabled = true,
  });
  final String farmId;
  final bool feed, fromInventory, enabled;
  final String? selectedId;
  final ValueChanged<bool> onSourceChanged;
  final ValueChanged<InventoryItem> onSelected;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = fromInventory
        ? ref.watch(inventoryStockProvider(farmId))
        : null;
    final items = (stock?.asData?.value ?? <InventoryItem>[])
        .where(
          (p) =>
              (p.category == 'Feed') == feed &&
              (p.available > 0 || p.id == selectedId),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('From Store', style: RecordFormDesign.label),
        const SizedBox(height: 6),
        AquaDropdownFormField<bool>(
          style: RecordFormDesign.value,
          decoration: RecordFormDesign.input,
          key: ValueKey('inventory-source-$fromInventory'),
          initialValue: fromInventory,
          items: const [
            DropdownMenuItem(value: false, child: Text('No')),
            DropdownMenuItem(value: true, child: Text('Yes')),
          ],
          onChanged: enabled ? (v) => onSourceChanged(v!) : null,
        ),
        if (fromInventory) ...[
          const SizedBox(height: 10),
          if (stock!.isLoading) const LinearProgressIndicator(),
          if (stock.hasError)
            Row(
              children: [
                Expanded(child: Text(inventoryError(stock.error!))),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(inventoryStockProvider(farmId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
          AquaDropdownFormField<String>(
            key: ValueKey('inventory-item-$selectedId-${items.length}'),
            initialValue: items.any((p) => p.id == selectedId)
                ? selectedId
                : null,
            isExpanded: true,
            style: RecordFormDesign.value,
            decoration: RecordFormDesign.input.copyWith(
              labelText: 'Store product',
            ),
            hint: Text(
              'Select product',
              style: CompactRecordControls.storeHint,
            ),
            items: [
              for (final p in items)
                DropdownMenuItem(
                  value: p.id,
                  child: Text(
                    '${p.variantLabel} · ${p.quantityLabel(p.available)} available',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RecordFormDesign.value,
                  ),
                ),
            ],
            onChanged: enabled
                ? (v) => onSelected(items.firstWhere((p) => p.id == v))
                : null,
          ),
          if (stock.hasValue && items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('No stock available. Add an item in Store first.'),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Stock and the pond’s input cost update when you save.',
              style: TextStyle(fontSize: 12, color: AquaColors.muted),
            ),
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key, this.initialFarmId});
  final String? initialFarmId;
  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen>
    with SessionDraftMixin<InventoryScreen> {
  @override
  String get sessionDraftKey => 'store/page/${widget.initialFarmId}';
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String?>(
      'farmId',
      () => farmId,
      (value) => farmId = value,
    ),
    SessionDraftValue<String?>(
      'monthKey',
      () => monthKey,
      (value) => monthKey = value,
    ),
  ];

  String? farmId, monthKey;
  @override
  void initState() {
    super.initState();
    farmId = widget.initialFarmId;
  }

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(currentFarmChoicesProvider);
    final choices = farms.asData?.value ?? <FarmChoice>[];
    final farm =
        choices.where((f) => f.id == farmId).firstOrNull ?? choices.firstOrNull;
    if (farm != null) {
      // Start the permission lookup alongside the Store overview requests so
      // Add a Store Record can reuse it without delaying navigation or its form.
      ref.watch(storeAccessProvider(farm.id));
    }
    return InventoryPage(
      title: 'Store',
      bottomNavigationBar: const RoleNav(role: 'farmer', index: 0),
      subtitle: farm?.name ?? 'Your farm',
      actions: [
        PopupMenuButton<String>(
          key: const ValueKey('store-menu'),
          tooltip: 'Store menu',
          enabled: farm != null,
          icon: const Icon(Icons.more_vert_rounded),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'activity', child: Text('Store Activity')),
          ],
          onSelected: (_) {
            if (farm == null) return;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    StoreActivityScreen(farmId: farm.id, farmName: farm.name),
              ),
            );
          },
        ),
      ],
      child: Column(
        children: [
          if (farms.isLoading) const LinearProgressIndicator(),
          if (farms.hasError)
            Expanded(
              child: _retry(
                farms.error!,
                () => ref.invalidate(seedFarmsProvider),
              ),
            ),
          if (choices.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: AquaDropdownFormField<String>(
                initialValue: farm?.id,
                decoration: const InputDecoration(labelText: 'Farm'),
                items: [
                  for (final f in choices)
                    DropdownMenuItem(value: f.id, child: Text(f.name)),
                ],
                onChanged: (value) => setState(() {
                  farmId = value;
                  monthKey = null;
                }),
              ),
            ),
          if (farm == null && farms.hasValue)
            const Expanded(
              child: Center(
                child: Text('Create a farm to start managing stock.'),
              ),
            ),
          if (farm != null)
            Expanded(
              child: StoreOverviewView(
                stock: ref.watch(inventoryStockProvider(farm.id)),
                plBalance: ref.watch(storePlBalanceProvider(farm.id)),
                monthlyConsumption: StoreMonthlyConsumptionView(
                  farmId: farm.id,
                  selectedMonth: monthKey,
                  onMonthChanged: (value) => setState(() => monthKey = value),
                ),
                onWarehouse: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => InventoryWarehouseScreen(farm: farm),
                  ),
                ),
                onPurchaseHistory: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StoreStockHistoryScreen(farm: farm),
                  ),
                ),
                onWarehouseCategory: (category) => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => InventoryWarehouseScreen(
                      farm: farm,
                      initialCategory: category,
                    ),
                  ),
                ),
                onManage: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => InventoryManageItemScreen(farm: farm),
                  ),
                ),
                onStockRetry: () =>
                    ref.invalidate(inventoryStockProvider(farm.id)),
                onRefresh: () async {
                  await Future.wait([
                    ref.refresh(inventoryStockProvider(farm.id).future),
                    ref.refresh(storePlBalanceProvider(farm.id).future),
                    ref.refresh(
                      storeMonthlyConsumptionProvider((
                        farmId: farm.id,
                        month: monthKey,
                      )).future,
                    ),
                  ]);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class InventoryWarehouseScreen extends ConsumerStatefulWidget {
  const InventoryWarehouseScreen({
    super.key,
    required this.farm,
    this.initialCategory,
  });

  final FarmChoice farm;
  // Null opens the complete warehouse; a category scopes this visit's stock.
  final String? initialCategory;

  @override
  ConsumerState<InventoryWarehouseScreen> createState() =>
      _InventoryWarehouseScreenState();
}

class _InventoryWarehouseScreenState
    extends ConsumerState<InventoryWarehouseScreen>
    with SessionDraftMixin<InventoryWarehouseScreen> {
  @override
  String get sessionDraftKey => 'store/warehouse-browse/${widget.farm.id}';

  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'search': search,
  };

  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<bool>(
      'showOutOfStock',
      () => showOutOfStock,
      (value) => showOutOfStock = value,
    ),
  ];

  late String category;
  bool showOutOfStock = false;
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    category = storeRecordCategories.contains(widget.initialCategory)
        ? widget.initialCategory!
        : 'All';
  }

  @override
  void onSessionDraftRestored() {
    // A category shortcut starts with all of that category's products, even
    // after a search on an earlier visit. View Store can retain its search.
    if (widget.initialCategory != null) search.clear();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(inventoryStockProvider(widget.farm.id));
    final access = ref.watch(storeAccessProvider(widget.farm.id));
    final categoryLabel = switch (category) {
      'PL Purchase' => 'PL',
      'Other' => 'Others',
      _ => category,
    };
    return InventoryPage(
      title: 'Warehouse stock',
      subtitle: category == 'All'
          ? widget.farm.name
          : '${widget.farm.name} · $categoryLabel',
      warehouseHeader: true,
      backgroundColor: Colors.white,
      child: stock.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _retry(
          error,
          () => ref.invalidate(inventoryStockProvider(widget.farm.id)),
        ),
        data: (items) => InventoryStockView(
          items: items,
          plBalance: ref.watch(storePlBalanceProvider(widget.farm.id)),
          onPlRetry: () =>
              ref.invalidate(storePlBalanceProvider(widget.farm.id)),
          onViewPl: () => showStorePlPurchases(context, farm: widget.farm),
          category: category,
          search: search.text,
          searchController: search,
          onCategoryChanged: (value) => setState(() {
            category = value;
            search.clear();
          }),
          onSearchChanged: (_) => setState(() {}),
          showOutOfStock: showOutOfStock,
          onShowOutOfStockChanged: (value) =>
              setState(() => showOutOfStock = value),
          canViewValues: access.asData?.value.canRemove == true,
          accessLoading: access.isLoading,
          onAccessRetry: access.hasError
              ? () => ref.invalidate(storeAccessProvider(widget.farm.id))
              : null,
          onViewProduct: (item) => showInventoryProductPurchases(
            context,
            farm: widget.farm,
            item: item,
          ),
          onRefresh: () async {
            ref.invalidate(storeAccessProvider(widget.farm.id));
            ref.invalidate(inventoryStockProvider(widget.farm.id));
            ref.invalidate(storePlBalanceProvider(widget.farm.id));
            ref.invalidate(storePlPurchaseHistoryProvider(widget.farm.id));
            await ref.read(inventoryStockProvider(widget.farm.id).future);
          },
          onAdd: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InventoryManageItemScreen(
                farm: widget.farm,
                initialCategory: category == 'All' ? null : category,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _retry(Object error, VoidCallback retry) => Center(
  child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(inventoryError(error)),
        TextButton(onPressed: retry, child: const Text('Retry')),
      ],
    ),
  ),
);

class InventoryManageItemScreen extends StatefulWidget {
  const InventoryManageItemScreen({
    super.key,
    required this.farm,
    this.initialCategory,
    this.editingEntry,
  });
  final FarmChoice farm;
  final String? initialCategory;
  final StoreEditEntry? editingEntry;
  @override
  State<InventoryManageItemScreen> createState() => _StoreRecordState();
}

class _StoreRecordState extends State<InventoryManageItemScreen> {
  bool saving = false;
  String? selectedCategory;
  String get displayedCategory => selectedCategory ?? 'Probiotics';
  late final Set<String> openedCategories;
  DateTime? purchaseDate;
  bool existingProduct = false;
  final selectedProducts = <String, StoreRepeatPurchase>{};

  @override
  void initState() {
    super.initState();
    selectedCategory = storeRecordCategories.contains(widget.initialCategory)
        ? widget.initialCategory
        : null;
    openedCategories = {displayedCategory};
  }

  void _changeCategory(String category, DateTime date, bool? existing) {
    if (saving || widget.editingEntry != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      selectedCategory = category;
      openedCategories.add(category);
      purchaseDate = date;
      if (existing != null) existingProduct = existing;
    });
  }

  void _openExistingProduct(StoreRepeatPurchase product) {
    if (saving || widget.editingEntry != null) return;
    setState(() {
      selectedProducts[product.category] = product;
      selectedCategory = product.category;
      openedCategories.add(product.category);
      existingProduct = true;
    });
  }

  void _savingChanged(bool value) {
    if (mounted && saving != value) setState(() => saving = value);
  }

  @override
  Widget build(BuildContext context) => PageNavigation(
    path: '/farmer/inventory',
    child: PopScope(
      canPop: !saving,
      child: InventoryPage(
        title: widget.editingEntry == null
            ? 'Add a Store Record'
            : 'Edit purchase',
        subtitle: widget.editingEntry == null ? null : widget.farm.name,
        child: StoreRecordTheme(
          child: IndexedStack(
            index: storeRecordCategories.indexOf(displayedCategory),
            sizing: StackFit.expand,
            children: [
              for (final category in storeRecordCategories)
                if (!openedCategories.contains(category))
                  const SizedBox.shrink()
                else if (category == 'PL Purchase')
                  StorePlPurchaseForm(
                    key: const ValueKey('store-pl-purchase'),
                    farm: widget.farm,
                    active: displayedCategory == category,
                    initialDate: purchaseDate,
                    onCategoryChanged: (category, date) =>
                        _changeCategory(category, date, null),
                    editingEntry: widget.editingEntry?.isPl == true
                        ? widget.editingEntry
                        : null,
                    onSaving: _savingChanged,
                  )
                else
                  _InventoryCategoryForm(
                    key: ValueKey(category),
                    farm: widget.farm,
                    initialCategory: category,
                    active: displayedCategory == category,
                    categorySelected: selectedCategory != null,
                    initialDate: purchaseDate,
                    existingProduct: existingProduct,
                    onCategoryChanged: _changeCategory,
                    selectedProduct: selectedProducts[category],
                    onProductSelected: _openExistingProduct,
                    editingEntry: category == widget.initialCategory
                        ? widget.editingEntry
                        : null,
                    onSaving: _savingChanged,
                  ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _InventoryCategoryForm extends ConsumerStatefulWidget {
  const _InventoryCategoryForm({
    super.key,
    required this.farm,
    required this.initialCategory,
    required this.onSaving,
    required this.onProductSelected,
    required this.onCategoryChanged,
    required this.active,
    required this.categorySelected,
    required this.existingProduct,
    this.initialDate,
    this.selectedProduct,
    this.editingEntry,
  });
  final FarmChoice farm;
  final String initialCategory;
  final ValueChanged<bool> onSaving;
  final ValueChanged<StoreRepeatPurchase> onProductSelected;
  final void Function(String category, DateTime date, bool existing)
  onCategoryChanged;
  final bool active, existingProduct, categorySelected;
  final DateTime? initialDate;
  final StoreRepeatPurchase? selectedProduct;
  final StoreEditEntry? editingEntry;
  @override
  ConsumerState<_InventoryCategoryForm> createState() =>
      _InventoryManageItemScreenState();
}

class _InventoryManageItemScreenState
    extends ConsumerState<_InventoryCategoryForm>
    with
        AutomaticKeepAliveClientMixin,
        SessionDraftMixin<_InventoryCategoryForm> {
  @override
  String get sessionDraftKey =>
      'store/purchase/${widget.farm.id}/${widget.initialCategory}/${widget.editingEntry?.id ?? 'new'}/${widget.editingEntry?.revision}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => {
    'manualFeedCode': manualFeedCode,
    'manualPackageName': manualPackageName,
    'manualBrandName': manualBrandName,
    'name': name,
    'quantity': quantity,
    'weight': weight,
    'price': price,
    'totalPrice': totalPrice,
  };
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<String>(
      'request',
      () => request,
      (value) => request = value,
    ),
    SessionDraftValue<String>(
      'category',
      () => category,
      (value) => category = value,
    ),
    SessionDraftValue<String>('brand', () => brand, (value) => brand = value),
    SessionDraftValue<String>('unit', () => unit, (value) => unit = value),
    SessionDraftValue<String?>(
      'feedNumber',
      () => feedNumber,
      (value) => feedNumber = value,
    ),
    SessionDraftValue<bool>(
      'manualFeedNumber',
      () => manualFeedNumber,
      (value) => manualFeedNumber = value,
    ),
    SessionDraftValue<String?>(
      'packageType',
      () => packageType,
      (value) => packageType = value,
    ),
    SessionDraftValue<bool>(
      'manualPackage',
      () => manualPackage,
      (value) => manualPackage = value,
    ),
    SessionDraftValue<bool>(
      'manualBrand',
      () => manualBrand,
      (value) => manualBrand = value,
    ),
    SessionDraftValue<String>(
      'manualBrandIdentity',
      () => manualBrandIdentity,
      (value) => manualBrandIdentity = value,
    ),
    SessionDraftValue<DateTime>(
      'recordDate',
      () => recordDate,
      (value) => recordDate = value,
    ),
    SessionDraftValue<double?>(
      'bagWeight',
      () => bagWeight,
      (value) => bagWeight = value,
    ),
    SessionDraftValue<bool>(
      'manualBagWeight',
      () => manualBagWeight,
      (value) => manualBagWeight = value,
    ),
    SessionDraftValue<bool>(
      'priceEdited',
      () => priceEdited,
      (value) => priceEdited = value,
    ),
    SessionDraftValue<bool>(
      'addExisting',
      () => addExisting,
      (value) => addExisting = value,
    ),
    SessionDraftValue<String?>(
      'previousProductKey',
      () => previousProductKey,
      (value) => previousProductKey = value,
    ),
    SessionDraftValue<List<StoreRepeatPurchase>>(
      'previousProducts',
      () => List<StoreRepeatPurchase>.of(previousProducts),
      (value) {
        previousProducts = List<StoreRepeatPurchase>.of(value);
      },
    ),
    SessionDraftValue<Map<String, Object?>?>(
      'newProductDraft',
      () => newProductDraft,
      (value) => newProductDraft = value,
    ),
    SessionDraftValue<Map<String, Object?>?>(
      'existingProductDraft',
      () => existingProductDraft,
      (value) => existingProductDraft = value,
    ),
    SessionDraftValue<String?>(
      'editRequest',
      () => editRequest,
      (value) => editRequest = value,
    ),
    SessionDraftValue<String?>(
      'editPayload',
      () => editPayload,
      (value) => editPayload = value,
    ),
  ];

  @override
  bool get wantKeepAlive => true;
  var form = GlobalKey<FormState>();
  final formScroll = ScrollController();
  bool showCategoryError = false;
  late String category;
  String brand = '', unit = 'bags';
  String? feedNumber;
  bool manualFeedNumber = false;
  final manualFeedCode = TextEditingController();
  final manualFeedFocus = FocusNode();
  String? packageType;
  bool manualPackage = false;
  final manualPackageName = TextEditingController();
  final manualPackageFocus = FocusNode();
  bool manualBrand = false;
  final manualBrandName = TextEditingController();
  final manualBrandFocus = FocusNode();
  String manualBrandIdentity = '';
  String get activeBrand =>
      manualBrand ? canonicalStoreBrand(manualBrandName.text) : brand;
  DateTime get today {
    final t = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateTime(t.year, t.month, t.day);
  }

  late DateTime recordDate = today;
  double? bagWeight;
  static const _manualBagWeightOption = -1.0;
  bool manualBagWeight = false;
  final manualBagWeightFocus = FocusNode();
  final name = TextEditingController(),
      quantity = TextEditingController(),
      weight = TextEditingController(),
      price = TextEditingController(),
      totalPrice = TextEditingController();
  String request = const Uuid().v4();
  bool busy = false;
  bool checkingSavedProduct = false;
  String? error;
  String? editRequest, editPayload;
  bool priceEdited = false, syncingPrice = false;
  bool fillingProduct = false;
  String lastPackSignature = '';
  String get packSignature => jsonEncode([
    feed ? bagWeight : double.tryParse(weight.text),
    feed
        ? 'bags'
        : (manualPackage
              ? manualPackageName.text.trim().toLowerCase()
              : packageType),
    unit,
  ]);
  bool get productChanged {
    final entry = editingEntry;
    if (entry == null || !entry.canEditProduct) return false;
    final baseUnit = feed || hasPackageWeight && unit != 'L' ? 'kg' : unit;
    final pack = feed
        ? 'bags'
        : manualPackage
        ? manualPackageName.text.trim().toLowerCase()
        : packageType;
    return (!feed &&
            storeProductNameKey(name.text) !=
                storeProductNameKey(entry.name)) ||
        (feed &&
            (activeBrand != entry.brand || feedNumber != entry.feedCode)) ||
        enteredWeight != entry.packageWeight ||
        baseUnit != entry.unit ||
        (hasPackageWeight && !feed && pack != entry.packageUnit.toLowerCase());
  }

  bool get categoryChanged => editing && category != editingEntry!.category;

  bool addExisting = false, loadingPrevious = false;
  bool noPrevious = false, previousFailed = false;
  int previousRequest = 0;
  int productLookupRequest = 0;
  List<StoreRepeatPurchase> previousProducts = [];
  String? previousProductKey;
  Map<String, Object?>? newProductDraft, existingProductDraft;
  bool get hasProductChoice => !editing;
  bool get showPurchaseFields =>
      !addExisting || !(loadingPrevious || noPrevious || previousFailed);
  bool get feed => category == 'Feed';
  bool get packagePurchase {
    if (feed) return false;
    if (editing) return editingEntry!.packageWeight != null;
    if (addExisting && previousProductKey != null) {
      return previousProducts
              .firstWhere((p) => p.key == previousProductKey)
              .weight !=
          null;
    }
    return [
      'Probiotics',
      'Minerals',
      'Chemicals',
      'Supplements',
      'Other',
    ].contains(category);
  }

  String get packageLabel => manualPackage
      ? (manualPackageName.text.trim().isEmpty
            ? 'Package'
            : manualPackageName.text.trim())
      : storePackageTypes[packageType] ?? 'Package';
  String get packageCountLabel {
    if (manualPackage) return packageLabel;
    final value = packageType ?? 'packages';
    return '${value[0].toUpperCase()}${value.substring(1)}';
  }

  String get feedBagCountLabel {
    final product = [
      storeBrandLabel(activeBrand),
      feedNumber ?? '',
    ].where((value) => value.trim().isNotEmpty).join(' ');
    return unit == 'kg'
        ? 'Quantity of ${product.isEmpty ? 'Feed' : product} Purchased (kg)'
        : 'Number of ${product.isEmpty ? 'Feed' : product} Bags Purchased';
  }

  bool get packaged {
    if (editing) return editingEntry!.packageWeight != null;
    if (addExisting && previousProductKey != null) {
      return previousProducts
              .firstWhere((p) => p.key == previousProductKey)
              .weight !=
          null;
    }
    return packagePurchase || ['Probiotics', 'Minerals'].contains(category);
  }

  bool get liquid => unit == 'L';
  bool get hasPackageWeight =>
      packaged &&
      (!liquid || packagePurchase || editingEntry?.packageWeight != null);
  bool get unitPriced =>
      feed ||
      addExisting ||
      packagePurchase ||
      [
        'Probiotics',
        'Minerals',
        'Chemicals',
        'Supplements',
      ].contains(editing ? editingEntry!.category : category);
  StoreEditEntry? get editingEntry => widget.editingEntry;
  bool get editing => editingEntry != null;
  String get editUnit {
    final entry = editingEntry!;
    if (packagePurchase &&
        entry.purchaseUnit == entry.packageUnit &&
        unit == entry.unit &&
        (manualPackage ? manualPackageName.text.trim() : packageType) ==
            entry.packageUnit) {
      return entry.packageUnit;
    }
    return unit;
  }

  double get editQuantity => packagePurchase && editUnit == unit
      ? double.parse(_baseQuantityText())
      : double.parse(quantity.text);
  bool get canChangeProduct => !editing || editingEntry!.canEditProduct;
  bool get canViewPrice =>
      !editing || editingEntry!.canEditPrice || editingEntry!.totalCost != null;
  bool get canChangePrice => !editing || editingEntry!.canEditPrice;
  double? get enteredWeight => feed ? bagWeight : double.tryParse(weight.text);
  double get editedPriceCost => unitPriced
      ? double.tryParse(totalPrice.text) ?? double.nan
      : double.tryParse(price.text) ?? double.nan;

  double get _repositoryPrice {
    if (!feed && unitPriced) {
      return double.tryParse(totalPrice.text) ?? double.nan;
    }
    final entered = double.tryParse(price.text) ?? double.nan;
    if (feed && editing && !priceEdited && entered.isFinite) {
      // Product corrections carry metadata through the add-purchase model,
      // whose bag rate permits two decimals. The edit RPC preserves the exact
      // saved rate independently when no replacement total is supplied.
      return double.parse(entered.toStringAsFixed(2));
    }
    return entered;
  }

  double get _savedBaseRate {
    final entry = editingEntry!;
    return (entry.data['unit_cost'] as num?)?.toDouble() ??
        (entry.quantity > 0 ? entry.totalCost! / entry.quantity : 0);
  }

  double get _enteredUnitFactor {
    if (packagePurchase) return enteredWeight ?? 0;
    if (feed) return enteredWeight ?? 0;
    if (hasPackageWeight && !['kg', 'L'].contains(unit)) {
      return enteredWeight ?? 0;
    }
    return 1;
  }

  String _rateText(double value) {
    // A saved receipt can have a repeating rate after a quantity correction.
    // Show that rate without converting the rounded display back into money.
    var text = value.toStringAsFixed(6);
    while (text.endsWith('0') && text.split('.').last.length > 2) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }

  String _purchaseTotalText() {
    final entry = editingEntry;
    if (entry != null &&
        !priceEdited &&
        entry.totalCost != null &&
        entry.quantity > 0) {
      final base = editedBaseQuantity;
      if (!base.isFinite ||
          base <= 0 ||
          (base * 1000 - (base * 1000).round()).abs() > .00001) {
        throw const FormatException(
          'Use a stock quantity with up to 3 decimal places.',
        );
      }
      if ((base - entry.quantity).abs() < .0000001) {
        return entry.totalCost!.toStringAsFixed(2);
      }
      return calculatedStorePurchaseTotalAtSavedRate(
        quantity: base.toStringAsFixed(3),
        unitCost: _savedBaseRate.toStringAsFixed(16),
      );
    }
    return calculatedStorePurchaseTotal(
      quantity: quantity.text,
      unitPrice: price.text,
      divisor: feed && unit == 'kg' ? (bagWeight?.toString() ?? '') : '1',
    );
  }

  void _syncPurchaseTotal() {
    if (!unitPriced || !canViewPrice) return;
    String value;
    try {
      value = _purchaseTotalText();
    } on FormatException {
      value = '';
    }
    if (totalPrice.text != value) totalPrice.text = value;
  }

  String get _unitPriceLabel {
    if (feed) return 'Price of each bag';
    if (packagePurchase) return 'Price of One $packageLabel';
    final each = switch (unit) {
      'packets' => 'packet',
      'bags' => 'bag',
      'bottles' => 'bottle',
      'units' => 'unit',
      _ => unit,
    };
    final product = switch (category) {
      'Probiotics' => 'probiotic',
      'Minerals' => 'mineral',
      'Chemicals' => 'chemical',
      'Supplements' => 'supplement',
      _ => 'item',
    };
    return 'Price of each $product ($each)';
  }

  String _baseQuantityText() {
    if (editing &&
        packagePurchase &&
        quantity.text == savedQuantityText &&
        enteredWeight == editingEntry!.packageWeight) {
      return editingEntry!.quantity.toStringAsFixed(3);
    }
    final converted = convertedStorePurchaseBaseQuantity(
      quantity: quantity.text,
      packageWeight: _quantityFactor.toString(),
    );
    if (packagePurchase && double.parse(converted) > 999999999) {
      throw const FormatException(
        'Converted stock quantity must not exceed 999999999.',
      );
    }
    return converted;
  }

  double get _quantityFactor => packagePurchase
      ? enteredWeight ?? 0
      : !editing
      ? (feed || hasPackageWeight) && !['kg', 'L'].contains(unit)
            ? enteredWeight ?? 0
            : 1.0
      : unit == editingEntry!.unit
      ? 1.0
      : editingEntry!.packageWeight ?? 0;

  bool get _belowUsedQuantity {
    final entry = editingEntry;
    if (entry == null) return false;
    // Preserve unchanged legacy package equivalents without rounding them back
    // into a different stock quantity. Changed counts must also cover actual use
    // before kg/L is rounded to the Store's three-decimal stock precision.
    final unrounded = packagePurchase && quantity.text == savedQuantityText
        ? entry.quantity
        : (double.tryParse(quantity.text) ?? 0) * _quantityFactor;
    return editedBaseQuantity + .0000001 < entry.consumedQuantity ||
        unrounded + .0000001 < entry.consumedQuantity;
  }

  String get _usedQuantityMessage =>
      'At least ${inventoryNumber(editingEntry!.consumedQuantity)} ${editingEntry!.unit} '
      'has already been used or removed. Enter enough units to cover this amount.';

  double get editedBaseQuantity {
    try {
      return double.parse(_baseQuantityText());
    } on FormatException {
      return 0;
    }
  }

  String get savedQuantityText {
    final entry = editingEntry!;
    return inventoryNumber(
      packagePurchase && entry.purchaseUnit != entry.packageUnit
          ? entry.quantity / entry.packageWeight!
          : entry.purchaseQuantity,
    );
  }

  List<String> get quantityUnits {
    final entry = editingEntry;
    if (entry != null && !canChangeProduct) {
      return {
        entry.unit,
        if (entry.packageWeight != null) entry.packageUnit,
        entry.purchaseUnit,
      }.toList();
    }
    return {
      if (feed) ...[
        'bags',
        'kg',
      ] else if (packaged) ...[
        'kg',
        'L',
        'packets',
        'bags',
        'bottles',
        'units',
      ] else ...[
        'kg',
        'L',
        'packets',
        'bags',
        'bottles',
        'units',
      ],
      if (entry != null) entry.purchaseUnit,
    }.toList();
  }

  @override
  void initState() {
    super.initState();
    category = widget.initialCategory;
    recordDate = widget.initialDate ?? today;
    unit = packagePurchase
        ? ''
        : feed
        ? 'bags'
        : 'kg';
    final entry = editingEntry;
    if (entry != null) {
      recordDate = entry.recordDate ?? today;
      unit = packagePurchase ? entry.unit : entry.purchaseUnit;
      quantity.text = savedQuantityText;
      if (packagePurchase) {
        manualPackage = !storePackageTypes.containsKey(entry.packageUnit);
        packageType = manualPackage ? null : entry.packageUnit;
        manualPackageName.text = manualPackage ? entry.packageUnit : '';
      }
      name.text = entry.name;
      brand = canonicalStoreBrand(entry.brand ?? '');
      feedNumber = entry.feedCode;
      bagWeight = entry.packageWeight;
      weight.text = entry.packageWeight == null
          ? ''
          : inventoryNumber(entry.packageWeight!);
      if (feed && !storeFeedNumbers.containsKey(brand)) {
        manualBrand = true;
        manualBrandName.text = brand;
        manualBrandIdentity = brand;
      }
      if (entry.totalCost != null) {
        final rate =
            (entry.data['unit_cost'] as num?)?.toDouble() ??
            (entry.quantity > 0 ? entry.totalCost! / entry.quantity : 0);
        price.text = unitPriced
            ? _rateText(
                feed
                    ? rate * _enteredUnitFactor
                    : entry.totalCost! / double.parse(quantity.text),
              )
            : entry.totalCost!.toStringAsFixed(2);
      }
    }
    manualFeedFocus.addListener(_feedIdentityCommitted);
    manualBrandFocus.addListener(_feedIdentityCommitted);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.selectedProduct != null) {
        _selectSuggestedProduct(widget.selectedProduct!);
      } else if (mounted && widget.existingProduct && !editing) {
        _chooseProductMode(true);
      }
    });
    lastPackSignature = packSignature;
    quantity.addListener(_quantityChanged);
    weight.addListener(_quantityChanged);
    price.addListener(_changed);
    _syncPurchaseTotal();
  }

  @override
  void didUpdateWidget(_InventoryCategoryForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !editing) {
      recordDate = widget.initialDate ?? recordDate;
      if (addExisting != widget.existingProduct) {
        _chooseProductMode(widget.existingProduct);
      }
    }
    if (widget.selectedProduct != oldWidget.selectedProduct &&
        widget.selectedProduct != null) {
      _selectSuggestedProduct(widget.selectedProduct!);
    }
  }

  // A name can have several pack options. The database reuses an exact
  // variant atomically; typing a name must never select an arbitrary variant.
  Future<bool> _checkExistingProduct({bool beforeSave = false}) async => false;

  void _feedIdentityCommitted() {
    if (!manualFeedFocus.hasFocus && !manualBrandFocus.hasFocus) {
      _checkExistingProduct();
    }
  }

  void _quantityChanged() {
    final entry = editingEntry;
    if (entry != null &&
        !syncingPrice &&
        !priceEdited &&
        entry.totalCost != null &&
        entry.quantity > 0 &&
        canViewPrice) {
      syncingPrice = true;
      final rate =
          (entry.data['unit_cost'] as num?)?.toDouble() ??
          entry.totalCost! / entry.quantity;
      price.text = unitPriced
          ? _rateText(rate * _enteredUnitFactor)
          : (rate * editedBaseQuantity).toStringAsFixed(2);
      syncingPrice = false;
    }
    _changed();
  }

  void _changed() {
    final signature = packSignature;
    if (!fillingProduct &&
        lastPackSignature.isNotEmpty &&
        signature != lastPackSignature) {
      lastPackSignature = signature;
      priceEdited = true;
      price.clear();
      totalPrice.clear();
    }
    _syncPurchaseTotal();
    if (mounted) setState(() {});
  }

  Map<String, Object?> _productDraft() => {
    'brand': brand,
    'unit': unit,
    'feedNumber': feedNumber,
    'manualFeedNumber': manualFeedNumber,
    'manualBrand': manualBrand,
    'manualPackage': manualPackage,
    'packageType': packageType,
    'bagWeight': bagWeight,
    'manualBagWeight': manualBagWeight,
    'previousProductKey': previousProductKey,
    'name': name.text,
    'quantity': quantity.text,
    'weight': weight.text,
    'price': price.text,
    'manualFeedCode': manualFeedCode.text,
    'manualBrandName': manualBrandName.text,
    'manualPackageName': manualPackageName.text,
  };

  void _restoreProductDraft(Map<String, Object?>? draft) {
    brand = draft?['brand'] as String? ?? '';
    unit = draft?['unit'] as String? ?? (feed ? 'bags' : '');
    feedNumber = draft?['feedNumber'] as String?;
    manualFeedNumber = draft?['manualFeedNumber'] == true;
    manualBrand = draft?['manualBrand'] == true;
    manualPackage = draft?['manualPackage'] == true;
    packageType = draft?['packageType'] as String?;
    bagWeight = draft?['bagWeight'] as double?;
    manualBagWeight = draft?['manualBagWeight'] == true;
    previousProductKey = draft?['previousProductKey'] as String?;
    for (final entry in {
      'name': name,
      'quantity': quantity,
      'weight': weight,
      'price': price,
      'manualFeedCode': manualFeedCode,
      'manualBrandName': manualBrandName,
      'manualPackageName': manualPackageName,
    }.entries) {
      entry.value.text = draft?[entry.key] as String? ?? '';
    }
    manualBrandIdentity = activeBrand;
    _syncPurchaseTotal();
  }

  Future<void> _chooseProductMode(bool existing) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (!existing) {
      previousRequest++;
      setState(() {
        if (addExisting) {
          if (showPurchaseFields) existingProductDraft = _productDraft();
          addExisting = false;
          _restoreProductDraft(newProductDraft);
          form = GlobalKey<FormState>();
        }
        loadingPrevious = noPrevious = previousFailed = false;
        error = null;
      });
      return;
    }
    if (loadingPrevious || (addExisting && !noPrevious && !previousFailed)) {
      return;
    }
    final request = ++previousRequest;
    setState(() {
      if (!addExisting) {
        newProductDraft = _productDraft();
        addExisting = true;
        _restoreProductDraft(existingProductDraft);
        form = GlobalKey<FormState>();
      }
      loadingPrevious = true;
      noPrevious = previousFailed = false;
      error = null;
    });
    try {
      final history = await ref.read(
        storeStockHistoryProvider(widget.farm.id).future,
      );
      final stock = await ref.read(
        inventoryStockProvider(widget.farm.id).future,
      );
      if (!mounted || request != previousRequest) return;
      final choices = storeFarmProducts(
        history,
        stock.map((p) => p.data),
      ).where((p) => p.category == category).toList();
      setState(() {
        previousProducts = choices;
        loadingPrevious = false;
        noPrevious = choices.isEmpty;
        if (choices.isNotEmpty) {
          if ((previousProductKey != null &&
                  !choices.any((p) => p.key == previousProductKey)) ||
              (feed &&
                  brand.isNotEmpty &&
                  !choices.any((p) => p.brand == brand))) {
            _restoreProductDraft(null);
          }
          form = GlobalKey<FormState>();
        }
      });
    } catch (_) {
      if (mounted && request == previousRequest) {
        setState(() {
          loadingPrevious = false;
          previousFailed = true;
        });
      }
    }
  }

  void _fillPreviousPurchase(StoreRepeatPurchase product) {
    fillingProduct = true;
    setState(() {
      previousProductKey = product.key;
      name.text = product.name;
      quantity.clear();
      weight.text = product.weight == null
          ? ''
          : inventoryNumber(product.weight!);
      price.text = product.packagePrice;
      if (feed) {
        brand = product.brand;
        feedNumber = product.feedCode;
        bagWeight = product.weight;
        manualBagWeight = false;
        manualBrand = manualFeedNumber = false;
        unit = 'bags';
      } else {
        unit = product.unit;
        manualPackage = !storePackageTypes.containsKey(product.packageUnit);
        packageType = manualPackage ? null : product.packageUnit;
        manualPackageName.text = manualPackage ? product.packageUnit : '';
      }
      error = null;
      lastPackSignature = packSignature;
      fillingProduct = false;
      _syncPurchaseTotal();
    });
  }

  void _selectSuggestedProduct(StoreRepeatPurchase product) {
    if (busy || editing) return;
    productLookupRequest++;
    if (product.category != category) {
      widget.onCategoryChanged(product.category, recordDate, true);
      widget.onProductSelected(product);
      return;
    }
    FocusScope.of(context).unfocus();
    previousRequest++;
    setState(() {
      newProductDraft = _productDraft();
      previousProducts = [
        product,
        ...previousProducts.where((choice) => choice.key != product.key),
      ];
      addExisting = true;
      loadingPrevious = noPrevious = previousFailed = false;
      form = GlobalKey<FormState>();
    });
    _fillPreviousPurchase(product);
  }

  Widget _existingProductField() => AquaDropdownFormField<String>(
    hideDisabledIcon: true,
    key: ValueKey('store-existing-product-$category-$previousProductKey'),
    initialValue: previousProductKey,
    isExpanded: true,
    style: CompactRecordControls.value,
    decoration: CompactRecordControls.storeInput('Select product'),
    hint: Text('Select product', style: CompactRecordControls.storeHint),
    icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
    items: [
      for (final product in previousProducts)
        DropdownMenuItem(
          value: product.key,
          child: Text(product.label, overflow: TextOverflow.ellipsis),
        ),
    ],
    validator: (value) => value == null ? 'Select product' : null,
    onChanged: busy
        ? null
        : (value) {
            if (value != null) {
              _fillPreviousPurchase(
                previousProducts.firstWhere((product) => product.key == value),
              );
            }
          },
  );

  Widget _existingFeedBrandField() => _field(
    'Feed Company/Brand',
    AquaDropdownFormField<String>(
      hideDisabledIcon: true,
      key: ValueKey('store-existing-feed-brand-$brand'),
      initialValue: brand.isEmpty ? null : brand,
      isExpanded: true,
      style: CompactRecordControls.value,
      decoration: CompactRecordControls.storeInput('Select Feed'),
      hint: Text('Select Feed', style: CompactRecordControls.storeHint),
      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
      items: [
        for (final value in previousProducts.map((p) => p.brand).toSet())
          DropdownMenuItem(value: value, child: Text(storeBrandLabel(value))),
      ],
      validator: (value) => value == null ? 'Select Feed' : null,
      onChanged: busy
          ? null
          : (value) {
              if (value == null) return;
              setState(() {
                brand = value;
                manualBrand = false;
                feedNumber = null;
                previousProductKey = null;
                bagWeight = null;
                manualBagWeight = false;
                weight.clear();
                quantity.clear();
                price.clear();
              });
            },
    ),
  );

  @override
  void dispose() {
    formScroll.dispose();
    manualBagWeightFocus.dispose();
    manualBrandFocus.dispose();
    manualBrandName.dispose();
    manualFeedFocus.dispose();
    manualFeedCode.dispose();
    manualPackageFocus.dispose();
    manualPackageName.dispose();
    for (final c in [name, quantity, weight, price, totalPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  InventoryPurchase _purchase() => InventoryPurchase(
    farmId: widget.farm.id,
    category: category,
    name: feed ? activeBrand : name.text,
    brand: feed ? activeBrand : null,
    feedCode: feed ? feedNumber : null,
    feedNumber: feed && [1, 2, 3, 4, 5].contains(int.tryParse(feedNumber ?? ''))
        ? int.parse(feedNumber!)
        : null,
    recordDate: recordDate,
    // Package counts become kg/L before calling the existing purchase RPC.
    // Keep the selected measurement and package metadata on the product.
    quantity: packagePurchase
        ? editing
              ? editQuantity
              : double.parse(_baseQuantityText())
        : double.tryParse(quantity.text) ?? double.nan,
    unit: editing ? editUnit : unit,
    packageWeight: feed
        ? bagWeight
        : hasPackageWeight
        ? double.tryParse(weight.text)
        : null,
    packageUnit: feed
        ? 'bags'
        : packagePurchase
        ? (manualPackage ? manualPackageName.text.trim() : packageType)
        : hasPackageWeight
        ? (['kg', 'L'].contains(unit)
              ? editingEntry?.packageUnit ??
                    (category == 'Minerals' ? 'bags' : 'packets')
              : unit)
        : null,
    // Feed's repository contract takes a bag rate. Other categories take the
    // full delivery amount, even though the form now accepts a unit rate.
    price: _repositoryPrice,
  );
  Future<void> _save() async {
    if (!showPurchaseFields || busy || checkingSavedProduct) return;
    FocusScope.of(context).unfocus();
    if (!editing && !widget.categorySelected) {
      setState(() => showCategoryError = true);
      await formScroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      return;
    }
    setState(() {
      checkingSavedProduct = true;
      error = null;
    });
    final matched = await _checkExistingProduct(beforeSave: true);
    if (!mounted) return;
    setState(() => checkingSavedProduct = false);
    if (matched) return;
    if (!mounted || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    widget.onSaving(true);
    try {
      final repo = ref.read(inventoryRepositoryProvider);
      if (editing) {
        final entry = editingEntry!;
        if (!entry.canEdit || entry.kind != 'purchase') {
          throw const FormatException('This purchase cannot be edited.');
        }
        if (_belowUsedQuantity) throw FormatException(_usedQuantityMessage);
        final replacement = productChanged ? _purchase() : null;
        final cost =
            canChangePrice &&
                (priceEdited || productChanged || entry.totalCost == null)
            ? editedPriceCost
            : null;
        final payload = jsonEncode([
          entry.id,
          entry.revision,
          seedDate(recordDate),
          editQuantity,
          editUnit,
          cost,
          replacement?.params('correction'),
          categoryChanged ? category : null,
        ]);
        if (editPayload != payload) {
          editPayload = payload;
          editRequest = const Uuid().v4();
        }
        await submitSessionDraft(
          () => repo.editPurchase(
            farmId: widget.farm.id,
            receiptId: entry.id,
            quantity: editQuantity,
            unit: editUnit,
            totalCost: cost,
            replacementProduct: replacement,
            category: categoryChanged && replacement == null ? category : null,
            recordDate: recordDate,
            expectedRevision: entry.revision,
            request: editRequest!,
          ),
        );
      } else {
        final purchase = _purchase();
        final brandRepository = feed && manualBrand
            ? ref.read(farmStoreBrandsRepositoryProvider(widget.farm.id))
            : null;
        final otherCategories = await submitSessionDraft(
          () => repo.purchaseWithCategoryNotice(purchase, request),
        );
        if (!mounted) return;
        if (otherCategories.isNotEmpty) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Product also saved elsewhere'),
              content: Text(
                '${formatStoreProductName(purchase.name)} already exists in '
                '${otherCategories.join(', ')}. This purchase was added to $category.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
          if (!mounted) return;
        }
        if (brandRepository != null &&
            !storeFeedNumbers.containsKey(purchase.brand) &&
            identical(
              brandRepository,
              ref.read(farmStoreBrandsRepositoryProvider(widget.farm.id)),
            )) {
          try {
            await brandRepository.add(purchase.brand!);
            if (mounted) {
              ref.invalidate(farmStoreBrandsProvider(widget.farm.id));
            }
          } catch (_) {
            // Remembering a picker choice must not fail a saved purchase.
          }
        }
      }
      if (!mounted) return;
      ref.invalidate(
        storeRecordDatesProvider((farmId: widget.farm.id, category: category)),
      );
      if (editing) {
        refreshStoreEdits(ref, widget.farm.id);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Purchase updated.')));
      } else {
        ref.invalidate(inventoryStockProvider(widget.farm.id));
        ref.invalidate(storeStockHistoryProvider(widget.farm.id));
      }
      clearSessionDraft();
      if (mounted) {
        widget.onSaving(false);
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = inventoryError(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        widget.onSaving(false);
      }
    }
  }

  Future<void> chooseDate() async {
    FocusScope.of(context).unfocus();
    final date = await showStoreRecordDatePicker(
      context: context,
      farmId: widget.farm.id,
      category: category,
      initialDate: recordDate,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (date != null && mounted) setState(() => recordDate = date);
  }

  void enterManualBrand() {
    FocusScope.of(context).unfocus();
    setState(() {
      manualBrand = true;
      manualBrandName.clear();
      manualBrandIdentity = '';
      feedNumber = null;
      manualFeedNumber = false;
      manualFeedCode.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && manualBrand) manualBrandFocus.requestFocus();
    });
  }

  Widget _feedNumberField() {
    if (addExisting) {
      final choices = previousProducts.where((p) => p.brand == activeBrand);
      return _drop<String>(
        'Feed number',
        feedNumber,
        choices.map((p) => p.feedCode).toSet().toList(),
        (value) {
          final variants = choices.where((p) => p.feedCode == value).toList();
          if (variants.length == 1) {
            _fillPreviousPurchase(variants.single);
          } else {
            setState(() {
              feedNumber = value;
              previousProductKey = null;
              bagWeight = null;
              manualBagWeight = false;
              weight.clear();
              quantity.clear();
              price.clear();
            });
          }
        },
        hint: activeBrand.isEmpty ? 'Select Feed first' : 'Select feed number',
        enabled: activeBrand.isNotEmpty,
      );
    }
    if (activeBrand.isEmpty && !manualBrand) {
      return _drop<String>(
        'Feed number',
        null,
        const [],
        (_) {},
        hint: 'Select Feed first',
        enabled: false,
      );
    }
    final codes = feedNumbersFor(activeBrand);
    if (codes != null && !manualFeedNumber) {
      return _drop(
        'Feed number',
        feedNumber,
        {
          ...codes,
          if (editing && feedNumber != null) feedNumber!,
          '__manual__',
        }.toList(),
        (value) {
          if (value == '__manual__') {
            setState(() {
              manualFeedNumber = true;
              manualFeedCode.text = feedNumber ?? '';
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) manualFeedFocus.requestFocus();
            });
          } else {
            setState(() => feedNumber = value);
            _checkExistingProduct();
          }
        },
        hint: 'Select feed number',
        enabled: canChangeProduct,
      );
    }
    final decoration = CompactRecordControls.storeInput(
      'Enter feed number',
      locked: !canChangeProduct,
    );
    return _field(
      'Feed number',
      codes != null
          ? InlineManualInput(
              hideDisabledIcon: true,
              inputKey: const ValueKey('store-manual-feed-number'),
              controller: manualFeedCode,
              focusNode: manualFeedFocus,
              enabled: !busy && canChangeProduct,
              style: CompactRecordControls.storeValue(
                locked: !canChangeProduct,
              ),
              decoration: decoration,
              onChanged: (value) => setState(() => feedNumber = value.trim()),
              validator: _feedCodeError,
              onSelectSaved: () {
                manualFeedFocus.unfocus();
                setState(() {
                  manualFeedNumber = false;
                  feedNumber = null;
                });
              },
            )
          : TextFormField(
              key: ValueKey('store-custom-feed-number-$activeBrand'),
              focusNode: manualFeedFocus,
              initialValue: feedNumber,
              enabled: !busy && canChangeProduct,
              style: CompactRecordControls.storeValue(
                locked: !canChangeProduct,
              ),
              decoration: decoration,
              onChanged: (value) => setState(() => feedNumber = value.trim()),
              validator: _feedCodeError,
            ),
    );
  }

  String? _feedCodeError(String? raw) {
    final value = raw?.trim() ?? '';
    return value.isEmpty ||
            value.length > 32 ||
            RegExp(r'[\x00-\x1F\x7F]').hasMatch(value) ||
            ['enter manually', '__manual__'].contains(value.toLowerCase())
        ? 'Enter a feed number, up to 32 characters.'
        : null;
  }

  Widget _feedBagWeightField() => manualBagWeight
      ? _field(
          'Weight of one bag (kg)',
          InlineManualInput(
            hideDisabledIcon: true,
            inputKey: const ValueKey('store-manual-bag-weight'),
            controller: weight,
            focusNode: manualBagWeightFocus,
            enabled: !busy && canChangeProduct,
            style: CompactRecordControls.storeValue(locked: !canChangeProduct),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                CompactRecordControls.storeInput(
                  'Enter bag weight',
                  locked: !canChangeProduct,
                ).copyWith(
                  suffixText: 'Kgs',
                  suffixStyle: CompactRecordControls.storeValue(
                    locked: !canChangeProduct,
                  ),
                ),
            validator: (raw) {
              final value = double.tryParse(raw?.trim() ?? '');
              if (value == null ||
                  !value.isFinite ||
                  value <= 0 ||
                  value > 999999999) {
                return 'Enter a bag weight greater than zero.';
              }
              if ((value * 1000 - (value * 1000).round()).abs() > .00001) {
                return 'Use up to 3 decimal places.';
              }
              return null;
            },
            onChanged: (raw) {
              final value = double.tryParse(raw.trim());
              bagWeight =
                  value != null &&
                      value.isFinite &&
                      value > 0 &&
                      value <= 999999999
                  ? value
                  : null;
              _quantityChanged();
            },
            onSelectSaved: () {
              manualBagWeightFocus.unfocus();
              setState(() {
                manualBagWeight = false;
                bagWeight = null;
                weight.clear();
              });
              _quantityChanged();
            },
          ),
        )
      : _drop<double>(
          'Weight of one bag (kg)',
          bagWeight,
          {
            10.0,
            15.0,
            20.0,
            25.0,
            if ((editing || addExisting) && bagWeight != null) bagWeight!,
            _manualBagWeightOption,
          }.toList(),
          (value) {
            if (value == _manualBagWeightOption) {
              setState(() {
                manualBagWeight = true;
                bagWeight = null;
                weight.clear();
              });
              _quantityChanged();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && manualBagWeight) {
                  manualBagWeightFocus.requestFocus();
                }
              });
            } else {
              bagWeight = value;
              _quantityChanged();
            }
          },
          optionLabel: (value) => value == _manualBagWeightOption
              ? 'Enter Manually'
              : inventoryNumber(value),
          hint: 'Select bag weight',
          enabled: canChangeProduct,
        );

  Widget _packageTypeField() => manualPackage
      ? _field(
          'Product Package Type',
          InlineManualInput(
            hideDisabledIcon: true,
            inputKey: const ValueKey('store-manual-package'),
            controller: manualPackageName,
            focusNode: manualPackageFocus,
            enabled: !busy && canChangeProduct,
            style: CompactRecordControls.storeValue(locked: !canChangeProduct),
            decoration: CompactRecordControls.storeInput(
              'Enter package type',
              locked: !canChangeProduct,
            ),
            onChanged: (_) => _changed(),
            validator: (value) => validStorePackageUnit(value)
                ? null
                : 'Enter a package type, up to 24 characters.',
            onSelectSaved: () {
              manualPackageFocus.unfocus();
              setState(() {
                manualPackage = false;
                packageType = null;
              });
            },
          ),
        )
      : _drop(
          'Product Package Type',
          packageType,
          [...storePackageTypes.keys, '__manual__'],
          (value) {
            if (value == '__manual__') {
              setState(() => manualPackage = true);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) manualPackageFocus.requestFocus();
              });
            } else {
              setState(() => packageType = value);
            }
          },
          hint: 'Select package type',
          enabled: canChangeProduct,
        );

  Widget _field(
    String label,
    Widget child, {
    String? helper,
    bool calculated = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (calculated)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label, style: CompactRecordControls.label)),
              const SizedBox(width: 10),
              Text('Calculated', style: CompactRecordControls.calculatedLabel),
            ],
          )
        else
          Text(label, style: CompactRecordControls.label),
        const SizedBox(height: 6),
        child,
        if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              helper,
              style: const TextStyle(
                fontSize: 12,
                height: 1.5,
                color: InventoryPalette.muted,
              ),
            ),
          ),
      ],
    ),
  );
  Widget _input(
    String label,
    TextEditingController c, {
    required String id,
    String? hint,
    TextStyle? hintStyle,
    String? helper,
    bool numeric = false,
    bool zeroAllowed = false,
    bool money = false,
    bool enabled = true,
    bool readOnly = false,
    String? suffix,
    ValueChanged<String>? onChanged,
  }) => _field(
    label,
    TextFormField(
      key: ValueKey('inventory-$id'),
      controller: c,
      enabled: !busy && enabled && !(editing && editingEntry!.protected),
      readOnly: readOnly,
      onChanged: onChanged,
      style: CompactRecordControls.storeValue(
        locked: !enabled,
        calculated: readOnly,
      ),
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration:
          CompactRecordControls.storeInput(
            hint ?? '',
            locked: !enabled,
            calculated: readOnly,
          ).copyWith(
            hintStyle: hintStyle,
            errorMaxLines: 3,
            prefixText: money ? '₹  ' : null,
            suffixIcon: !enabled
                ? CompactRecordControls.storeLockIcon
                : suffix == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Align(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        suffix,
                        style: CompactRecordControls.value.copyWith(
                          color: InventoryPalette.muted,
                        ),
                      ),
                    ),
                  ),
            suffixIconConstraints: !enabled
                ? CompactRecordControls.storeLockConstraints
                : suffix == null
                ? null
                : const BoxConstraints(minWidth: 0, minHeight: 0),
            prefixStyle: TextStyle(
              color: !enabled
                  ? CompactRecordControls.storeLockedText
                  : readOnly
                  ? AquaColors.brandStrong
                  : InventoryPalette.muted,
              fontSize: 13,
            ),
          ),
      validator: (text) {
        if (!enabled) return null;
        if (readOnly) {
          if (quantity.text.trim().isEmpty ||
              price.text.trim().isEmpty ||
              (feed && bagWeight == null)) {
            return null;
          }
          try {
            _purchaseTotalText();
            return null;
          } on FormatException catch (e) {
            return e.message.toString();
          }
        }
        if (text == null || text.trim().isEmpty) {
          return numeric ? 'Enter $label' : 'Enter a product name';
        }
        if (numeric) {
          final value = double.tryParse(text);
          if (value == null ||
              !value.isFinite ||
              (zeroAllowed ? value < 0 : value <= 0)) {
            return 'Enter a quantity greater than zero';
          }
          if (!money &&
              (value * 1000 - (value * 1000).round()).abs() > .00001) {
            return 'Use up to 3 decimal places';
          }
          if (money &&
              (!editing || priceEdited || id != 'price') &&
              (value * 100 - (value * 100).round()).abs() > .00001) {
            return 'Use up to 2 decimal places';
          }
          final unchangedSavedRate =
              editing && unitPriced && id == 'price' && !priceEdited;
          if (!unchangedSavedRate &&
              (money ? value > 999999999999.99 : value > 999999999)) {
            return 'Enter a smaller value';
          }
          if (id == 'quantity' &&
              (!feed || bagWeight != null) &&
              (!packaged || (double.tryParse(weight.text) ?? 0) > 0)) {
            try {
              _baseQuantityText();
            } on FormatException catch (e) {
              return e.message.toString();
            }
          }
          if (id == 'quantity' && _belowUsedQuantity) {
            return _usedQuantityMessage;
          }
        }
        return null;
      },
    ),
    helper: id == 'quantity' && editing && editingEntry!.consumedQuantity > 0
        ? 'Already used from this purchase: '
              '${inventoryNumber(editingEntry!.consumedQuantity)} ${editingEntry!.unit}.'
        : helper,
    calculated: readOnly,
  );
  Widget _drop<T>(
    String label,
    T? value,
    List<T> values,
    ValueChanged<T> changed, {
    String? hint,
    String? helper,
    bool enabled = true,
    String Function(T)? optionLabel,
  }) => _field(
    label,
    AquaDropdownFormField<T>(
      hideDisabledIcon: true,
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      style: CompactRecordControls.storeValue(locked: !enabled),
      decoration: CompactRecordControls.storeInput(
        hint ?? '',
        locked: !enabled,
      ),
      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
      hint: hint == null
          ? null
          : Text(hint, style: CompactRecordControls.storeHint),
      items: [
        for (final v in values)
          DropdownMenuItem(
            value: v,
            child: Text(
              optionLabel != null
                  ? optionLabel(v)
                  : v == '__manual__'
                  ? 'Enter Manually'
                  : label == 'Product Package Type' &&
                        storePackageTypes.containsKey(v)
                  ? storePackageTypes[v]!
                  : packagePurchase && v == 'kg'
                  ? 'Kgs'
                  : v == 'L'
                  ? 'Liters'
                  : v is num
                  ? inventoryNumber(v)
                  : v.toString(),
            ),
          ),
      ],
      validator: (v) => !enabled
          ? null
          : v == null
          ? (hint ?? 'Select an option')
          : null,
      onChanged: busy || !enabled || values.isEmpty
          ? null
          : (v) {
              if (v != null) {
                changed(v);
                _changed();
              }
            },
    ),
    helper: helper,
  );

  Widget _totals() {
    double nonnegative(TextEditingController c) {
      final v = double.tryParse(c.text);
      return v != null && v.isFinite && v >= 0 ? v : 0;
    }

    final paid = nonnegative(price);
    final w = feed ? bagWeight ?? 0 : nonnegative(weight);
    final added = editedBaseQuantity;
    final saved = editingEntry;
    final cost = unitPriced
        ? double.tryParse(totalPrice.text) ?? 0
        : saved != null &&
              !priceEdited &&
              saved.totalCost != null &&
              saved.quantity > 0
        ? ((saved.data['unit_cost'] as num?)?.toDouble() ??
                  saved.totalCost! / saved.quantity) *
              added
        : paid;
    final baseUnit = editing
        ? editingEntry!.unit
        : feed || (hasPackageWeight && unit != 'L')
        ? 'kg'
        : unit;
    final rows = <(String, String)>[
      ('Quantity added', '${inventoryNumber(added)} $baseUnit'),
      if (feed || hasPackageWeight)
        (
          feed ? 'Equivalent bags' : 'Equivalent units',
          w > 0 && added > 0 ? inventoryNumber(added / w) : '—',
        ),
      if (canViewPrice && (feed || !packaged)) ('Purchase cost', _money(cost)),
      if (canViewPrice && (feed || packaged))
        ('Cost per $baseUnit', _money(added > 0 ? cost / added : 0)),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: InventoryPalette.line),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: InventoryPalette.line),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: InventoryPalette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    rows[i].$2,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: InventoryPalette.deepBlue,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (hasProductChoice &&
        (loadingPrevious || addExisting || noPrevious || previousFailed)) {
      ref.watch(storeStockHistoryProvider(widget.farm.id));
    }
    final localBrands = ref.watch(farmStoreBrandsProvider(widget.farm.id));
    final brands = [
      ...storeFeedNumbers.keys,
      ...{
        ...?localBrands.asData?.value,
        brand,
      }.where((b) => b.isNotEmpty && !storeFeedNumbers.containsKey(b)),
    ];
    final access = ref.watch(storeAccessProvider(widget.farm.id));
    return RecordFormFocus(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Form(
              key: form,
              child: ListView(
                controller: formScroll,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                children: [
                  _field(
                    'Date',
                    OutlinedButton(
                      key: ValueKey('store-date-$category'),
                      style: CompactRecordControls.storeDate,
                      onPressed: busy || editing && editingEntry!.protected
                          ? null
                          : chooseDate,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              DateFormat('dd MMMM yyyy').format(recordDate),
                            ),
                          ),
                          const Icon(Icons.calendar_today_outlined, size: 18),
                        ],
                      ),
                    ),
                  ),
                  StoreRecordCategoryField(
                    // Cached forms must discard the selector's navigation
                    // choice when they leave or return to the screen.
                    key: ValueKey(widget.active),
                    category: widget.categorySelected ? category : null,
                    showError: showCategoryError,
                    enabled:
                        !busy && (!editing || editingEntry!.canEditCategory),
                    categories: editing && editingEntry!.canEditCategory
                        ? editableStoreCategories
                        : storeRecordCategories,
                    onChanged: (value) {
                      if (editing) {
                        setState(() => category = value);
                      } else {
                        widget.onCategoryChanged(
                          value,
                          recordDate,
                          addExisting,
                        );
                      }
                    },
                  ),
                  if (hasProductChoice)
                    StoreProductEntryChoice(
                      category: category,
                      existing: addExisting,
                      enabled: !busy,
                      loading: loadingPrevious,
                      empty: noPrevious,
                      failed: previousFailed,
                      onChanged: _chooseProductMode,
                    ),
                  if (showPurchaseFields) ...[
                    if (addExisting && previousProductKey != null) ...[
                      const Text(
                        'Saved product details loaded. Enter quantity and price for this purchase.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AquaColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (editing && !canChangeProduct) ...[
                      Text(
                        editingEntry!.protected
                            ? 'Only the category can change. Earlier pond records will stay unchanged.'
                            : editingEntry!.canEditCategory
                            ? 'You can change the category, date, quantity and price. Packaging details are fixed.'
                            : 'Edit the date, quantity purchased and price per unit. Product details are fixed.',
                        key: const ValueKey('purchase-edit-product-fixed'),
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: AquaColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (feed) ...[
                      if (addExisting)
                        _existingFeedBrandField()
                      else
                        _field(
                          'Feed Company/Brand',
                          manualBrand
                              ? InlineManualInput(
                                  hideDisabledIcon: true,
                                  inputKey: const ValueKey(
                                    'store-manual-brand',
                                  ),
                                  controller: manualBrandName,
                                  focusNode: manualBrandFocus,
                                  enabled: !busy && canChangeProduct,
                                  style: CompactRecordControls.storeValue(
                                    locked: !canChangeProduct,
                                  ),
                                  decoration: CompactRecordControls.storeInput(
                                    'Enter feed company/brand',
                                    locked: !canChangeProduct,
                                  ).copyWith(errorMaxLines: 3),
                                  textCapitalization: TextCapitalization.words,
                                  onChanged: (value) => setState(() {
                                    final next = canonicalStoreBrand(value);
                                    if (next != manualBrandIdentity) {
                                      feedNumber = null;
                                      manualFeedNumber = false;
                                      manualFeedCode.clear();
                                      manualBrandIdentity = next;
                                    }
                                  }),
                                  validator: (raw) {
                                    final value = canonicalStoreBrand(
                                      raw ?? '',
                                    );
                                    return value.isEmpty ||
                                            value.length > 100 ||
                                            [
                                              'enter manually',
                                              '__manual__',
                                            ].contains(value.toLowerCase())
                                        ? 'Enter a brand name, up to 100 characters.'
                                        : null;
                                  },
                                  onSelectSaved: () {
                                    manualBrandFocus.unfocus();
                                    setState(() {
                                      manualBrand = false;
                                      feedNumber = null;
                                      manualFeedNumber = false;
                                      manualFeedCode.clear();
                                    });
                                  },
                                )
                              : AquaDropdownFormField<String>(
                                  hideDisabledIcon: true,
                                  key: ValueKey('store-brand-$brand'),
                                  initialValue: brand.isEmpty ? null : brand,
                                  isExpanded: true,
                                  style: CompactRecordControls.storeValue(
                                    locked: !canChangeProduct,
                                  ),
                                  decoration: CompactRecordControls.storeInput(
                                    'Select Feed',
                                    locked: !canChangeProduct,
                                  ),
                                  hint: Text(
                                    'Select Feed',
                                    style: CompactRecordControls.storeHint,
                                  ),
                                  validator: (value) =>
                                      value == null ? 'Select Feed' : null,
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 19,
                                  ),
                                  items: [
                                    for (final b in brands)
                                      DropdownMenuItem(
                                        value: b,
                                        child: Text(storeBrandLabel(b)),
                                      ),
                                    const DropdownMenuItem(
                                      value: '__manual__',
                                      child: Text('Enter Manually'),
                                    ),
                                  ],
                                  onChanged: busy || !canChangeProduct
                                      ? null
                                      : (value) {
                                          if (value == '__manual__') {
                                            enterManualBrand();
                                          } else if (value != null) {
                                            setState(() {
                                              brand = value;
                                              manualBrandName.clear();
                                              manualBrandIdentity = '';
                                              feedNumber = null;
                                              manualFeedNumber = false;
                                              manualFeedCode.clear();
                                            });
                                          }
                                        },
                                ),
                        ),
                      _feedNumberField(),
                      if (addExisting &&
                          previousProducts
                                  .where(
                                    (p) =>
                                        p.brand == activeBrand &&
                                        p.feedCode == feedNumber,
                                  )
                                  .length >
                              1)
                        _field(
                          'Saved pack option',
                          AquaDropdownFormField<String>(
                            key: const ValueKey('store-feed-pack-variant'),
                            initialValue: previousProductKey,
                            isExpanded: true,
                            decoration: CompactRecordControls.storeInput(
                              'Choose a saved pack, or enter new packaging below',
                            ),
                            items: [
                              for (final p in previousProducts.where(
                                (p) =>
                                    p.brand == activeBrand &&
                                    p.feedCode == feedNumber,
                              ))
                                DropdownMenuItem(
                                  value: p.key,
                                  child: Text(
                                    p.label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (key) {
                                    if (key != null) {
                                      _fillPreviousPurchase(
                                        previousProducts.firstWhere(
                                          (p) => p.key == key,
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ),
                      ...[
                        _feedBagWeightField(),
                        _input(
                          feedBagCountLabel,
                          quantity,
                          id: 'quantity',
                          numeric: true,
                          hint: '10',
                          hintStyle: CompactRecordControls.storeHint.copyWith(
                            color: const Color(0xFF6B797C),
                          ),
                        ),
                      ],
                    ] else
                      _field(
                        packagePurchase ? 'Product Name' : 'Product name',
                        addExisting
                            ? _existingProductField()
                            : StoreProductNameField(
                                farmId: widget.farm.id,
                                category: category,
                                controller: name,
                                enabled: !busy && canChangeProduct,
                                onProductSelected: editing
                                    ? null
                                    : _selectSuggestedProduct,
                                onNameCommitted: (_) => _checkExistingProduct(),
                              ),
                        helper: packagePurchase
                            ? null
                            : 'Enter any product name.',
                      ),
                    if (packagePurchase) ...[
                      _packageTypeField(),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _input(
                              'Weight of One $packageLabel',
                              weight,
                              id: 'weight',
                              numeric: true,
                              hint: '0.5',
                              enabled: canChangeProduct,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: _drop(
                              'Enter in',
                              unit.isEmpty ? null : unit,
                              ['kg', 'L'],
                              (value) {
                                unit = value;
                                _quantityChanged();
                              },
                              hint: 'Select unit',
                              enabled: canChangeProduct,
                            ),
                          ),
                        ],
                      ),
                      _input(
                        'Total Number of $packageCountLabel Purchased',
                        quantity,
                        id: 'quantity',
                        numeric: true,
                        hint: '10',
                        hintStyle: CompactRecordControls.storeHint.copyWith(
                          color: const Color(0xFF6B797C),
                        ),
                      ),
                    ] else if (!feed)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _input(
                              'Total Quantity Received',
                              quantity,
                              id: 'quantity',
                              numeric: true,
                              hint: 'e.g. 10',
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: _drop(
                              'Enter in',
                              unit,
                              quantityUnits,
                              (v) {
                                unit = v;
                                _quantityChanged();
                              },
                              enabled: canChangeProduct,
                            ),
                          ),
                        ],
                      ),
                    if (!feed && hasPackageWeight && !packagePurchase)
                      _input(
                        category == 'Probiotics'
                            ? 'Weight of each probiotic'
                            : 'Weight of each mineral',
                        weight,
                        id: 'weight',
                        numeric: true,
                        enabled: canChangeProduct,
                        hint: 'e.g. 1',
                        helper:
                            'Weight of one unit, not the total. For 500 g, enter 0.5 kg.',
                      ),
                    if (canViewPrice)
                      _input(
                        unitPriced ? _unitPriceLabel : 'Total purchase price',
                        price,
                        id: 'price',
                        numeric: true,
                        zeroAllowed: true,
                        money: true,
                        enabled: canChangePrice,
                        onChanged: editing
                            ? (_) {
                                priceEdited = true;
                                _changed();
                              }
                            : null,
                        hint: '0.00',
                        helper: packagePurchase
                            ? null
                            : feed
                            ? 'Price for one bag of the selected weight.'
                            : unitPriced
                            ? 'Price for one selected unit. The total is calculated automatically.'
                            : 'Full amount paid for this delivery.',
                      ),
                    if (canViewPrice && unitPriced)
                      _input(
                        packagePurchase
                            ? 'Total Purchase Price'
                            : 'Total purchase price',
                        totalPrice,
                        id: 'total-price',
                        numeric: true,
                        zeroAllowed: true,
                        money: true,
                        readOnly: true,
                        hint: '0.00',
                      ),
                    _totals(),
                    if (editing && !canViewPrice)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Purchase prices are visible to the farm owner.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AquaColors.muted,
                          ),
                        ),
                      ),
                  ],
                  if (showPurchaseFields && !editing && access.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Store access could not be loaded. Check your connection and try again.',
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => ref.invalidate(
                                    storeAccessProvider(widget.farm.id),
                                  ),
                            child: const Text('Retry Store access'),
                          ),
                        ],
                      ),
                    ),
                  if (showPurchaseFields && error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        error!,
                        style: const TextStyle(color: AquaColors.danger),
                      ),
                    ),
                  if (editing && error != null)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              clearSessionDraft();
                              refreshStoreEdits(ref, widget.farm.id);
                              Navigator.of(context).pop();
                            },
                      child: const Text('Reload saved entries'),
                    ),
                ],
              ),
            ),
          ),
          if (showPurchaseFields)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: InventoryPalette.line)),
              ),
              child: FilledButton(
                key: editing ? const ValueKey('save-purchase-edit') : null,
                style: CompactRecordControls.save,
                onPressed:
                    busy ||
                        checkingSavedProduct ||
                        loadingPrevious ||
                        (editing
                            ? !editingEntry!.canEdit
                            : access.asData?.value.canAdd != true)
                    ? null
                    : _save,
                child: Text(
                  busy
                      ? 'Saving…'
                      : checkingSavedProduct
                      ? 'Checking saved products…'
                      : editing
                      ? 'Save changes'
                      : 'Add To Store',
                ),
              ),
            ),
        ],
      ),
    );
  }
}
