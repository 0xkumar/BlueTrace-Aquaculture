import 'dart:convert';

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_pl_purchase_form.dart';
import 'store_record_tabs_test.dart' show storeDrop, revealStore;
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _farm = FarmChoice('farm', 'Blue Farm');
Finder _key(String key) => find.byKey(ValueKey(key));

class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the stock and purchase history caches alive across navigation. An
    // edit must invalidate them to update this page when the farmer returns.
    final stock = ref.watch(inventoryStockProvider(_farm.id));
    final history = ref.watch(storeStockHistoryProvider(_farm.id));
    final pondHistory = ref.watch(pondHistoryProvider('pond'));
    return Scaffold(
      body: Column(
        children: [
          Text(
            stock.asData?.value
                    .map((row) => inventoryNumber(row.remaining))
                    .join(',') ??
                '',
            key: const ValueKey('observed-stock'),
          ),
          Text(
            history.asData?.value
                    .map(
                      (row) =>
                          '${row.id}:${inventoryNumber(row.quantity)}:${row.previousQuantity}:${row.quantityAfter}',
                    )
                    .join(';') ??
                '',
            key: const ValueKey('observed-history'),
          ),
          Text(
            '${pondHistory.asData?.value.feedEntries.fold<double>(0, (sum, row) => sum + (row.costRupees ?? 0)) ?? 0}',
            key: const ValueKey('observed-pond-cost'),
          ),
          for (final route in <String, Widget>{
            'Manage': const InventoryManageItemScreen(
              farm: _farm,
              initialCategory: 'Feed',
            ),
            'Edits': const StoreEditHistoryScreen(farm: _farm),
            'Purchases': const StoreStockHistoryScreen(farm: _farm),
            'Warehouse': const InventoryWarehouseScreen(farm: _farm),
          }.entries)
            TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => route.value)),
              child: Text('Open ${route.key}'),
            ),
        ],
      ),
    );
  }
}

Future<StorePlRepository> _pump(
  WidgetTester t,
  InventoryRepository repo, {
  StorePlRepository? pl,
  List<StoreEditEntry>? entries,
  double width = 390,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final plRepo = pl ?? StorePlRepository(demo: true, inventory: repo);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repo),
        storePlRepositoryProvider.overrideWithValue(plRepo),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        applicationCatalogProvider.overrideWith((ref) async => []),
        localTreatmentProductsProvider.overrideWith((ref) async => []),
        if (entries != null)
          storeEditHistoryProvider(
            _farm.id,
          ).overrideWith((ref) async => entries),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const _Home(),
      ),
    ),
  );
  await t.pumpAndSettle();
  return plRepo;
}

Future<void> _open(WidgetTester t, String route) async {
  await t.tap(find.text('Open $route'));
  await t.pumpAndSettle();
}

Future<void> _reveal(WidgetTester t, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      160,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
  } else {
    await t.ensureVisible(finder);
  }
  await t.pumpAndSettle();
}

Future<void> _edit(WidgetTester t, String id) async {
  final entry = _key('store-edit-entry-$id');
  await _reveal(t, entry);
  await t.tap(entry);
  await t.pumpAndSettle();
  await t.pump(const Duration(seconds: 4));
  await t.pumpAndSettle();
}

Future<void> _enter(WidgetTester t, String id, String value) async {
  final pl = find.byType(StorePlPurchaseForm).evaluate().isNotEmpty;
  final field = _key(
    pl ? 'store-pl-$id' : 'inventory-${id == 'total-cost' ? 'price' : id}',
  );
  if (id == 'quantity') {
    final scroll = t.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    scroll.position.jumpTo(0);
    await t.pumpAndSettle();
  }
  await _reveal(t, field);
  await t.enterText(field, value);
  await t.pumpAndSettle();
}

Future<void> _save(WidgetTester t) async {
  final save = find.byType(StorePlPurchaseForm).evaluate().isNotEmpty
      ? _key('store-pl-save')
      : _key('save-purchase-edit');
  FocusManager.instance.primaryFocus?.unfocus();
  await t.pumpAndSettle();
  await t.tap(save);
  await t.pumpAndSettle();
}

Future<void> _seedFeed(
  InventoryRepository repo, {
  double kilograms = 50,
  double consumed = 0,
  bool bags = false,
}) async {
  final today = storePlToday();
  await repo.purchase(
    InventoryPurchase(
      farmId: _farm.id,
      category: 'Feed',
      name: 'Avanti',
      brand: 'Avanti',
      feedCode: '2',
      recordDate: today.subtract(const Duration(days: 1)),
      quantity: bags ? kilograms / 25 : kilograms,
      unit: bags ? 'bags' : 'kg',
      packageWeight: 25,
      packageUnit: 'bags',
      price: 1750,
    ),
    'first',
  );
  if (consumed == 0) return;
  final pond = QuickPond({
    'id': 'pond',
    'name': 'Pond One',
    'farm_id': _farm.id,
    'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
    'purchased_pl': 10000,
    'bonus_pl': 0,
    'status': 'ACTIVE',
  });
  final prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(QuickInputRepository.pondsKey, [
    jsonEncode(pond.data),
  ]);
  final item = (await repo.stock(_farm.id)).single;
  await repo.saveFeed(
    pond: pond,
    date: today,
    productId: item.feedProductId,
    inventoryProductId: item.id,
    sessions: const [null, null, null, null],
    total: consumed,
    feedingTime: '08:00',
    notes: '',
  );
}

String _text(WidgetTester t, String key) => t.widget<Text>(_key(key)).data!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final category in ['Probiotics', 'Minerals']) {
    testWidgets(
      '$category liquid stock can be corrected from Purchase history',
      (t) async {
        final repo = InventoryRepository(demo: true);
        await repo.purchase(
          InventoryPurchase(
            farmId: _farm.id,
            category: category,
            name: 'Liquid balance',
            quantity: 2.5,
            unit: 'L',
            price: 300.63,
            recordDate: storePlToday(),
          ),
          'liquid',
        );
        await _pump(t, repo);
        await _open(t, 'Purchases');
        await t.tap(_key('edit-store-entries'));
        await t.pumpAndSettle();
        await _edit(t, 'liquid');
        await _enter(t, 'quantity', '3.5');
        await _save(t);
        expect(find.text('Purchase updated.'), findsOneWidget);
        final item = (await repo.stock(_farm.id)).single;
        expect(item.unit, 'L');
        expect(item.remaining, 3.5);
        expect(item.packageWeight, isNull);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Purchase history edits refresh cached stock and later receipt snapshots',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo, consumed: 30);
      await repo.purchase(
        InventoryPurchase(
          farmId: _farm.id,
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '2',
          recordDate: storePlToday(),
          quantity: 10,
          unit: 'kg',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1750,
        ),
        'restock',
      );
      await _pump(t, repo);
      expect(_text(t, 'observed-stock'), '30');
      await _open(t, 'Purchases');
      await t.tap(_key('edit-store-entries'));
      await t.pumpAndSettle();
      expect(find.text('Edit Store entries'), findsOneWidget);
      await _edit(t, 'first');
      await _enter(t, 'quantity', '60');
      await _reveal(t, _key('inventory-total-price'));
      expect(find.text('60 kg'), findsOneWidget);
      expect(
        t.widget<TextFormField>(_key('inventory-total-price')).controller!.text,
        '4200.00',
      );
      await _save(t);
      expect(find.text('Purchase updated.'), findsOneWidget);
      expect(find.text('Edit Store entries'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(_text(t, 'observed-stock'), '40');
      expect(_text(t, 'observed-history'), contains('first:60:0.0:60.0'));
      expect(_text(t, 'observed-history'), contains('restock:10:30.0:40.0'));

      await _open(t, 'Purchases');
      await _reveal(t, _key('purchase-row-first'));
      expect(
        find.descendant(
          of: _key('purchase-row-first'),
          matching: find.text('60 kg'),
        ),
        findsOneWidget,
      );
      await t.tap(_key('purchase-row-first'));
      await t.pumpAndSettle();
      await _reveal(t, find.text('Stock change'));
      expect(find.text('60 kg'), findsWidgets);
      expect(find.text('50 kg'), findsNothing);
      await _reveal(t, _key('purchase-detail-close'));
      await t.tap(_key('purchase-detail-close'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await _open(t, 'Warehouse');
      expect(find.text('40 kg'), findsWidgets);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'purchase decrease below pond use is blocked and exact floor succeeds',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo, consumed: 30);
      await _pump(t, repo);
      await _open(t, 'Edits');
      await _edit(t, 'first');
      await _enter(t, 'quantity', '20');
      await _save(t);
      expect(find.textContaining('At least 30 kg'), findsOneWidget);
      expect((await repo.stock(_farm.id)).single.remaining, 20);
      expect((await repo.stockHistory(_farm.id)).single.quantity, 50);
      await _enter(t, 'quantity', '30');
      await _save(t);
      expect(find.text('Edit Store entries'), findsOneWidget);
      expect((await repo.stock(_farm.id)).single.remaining, 0);
      expect((await repo.stockHistory(_farm.id)).single.quantity, 30);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('package edits compare the converted quantity with pond use', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _seedFeed(repo, consumed: 30, bags: true);
    await _pump(t, repo, width: 320, scale: 1.5);
    await _open(t, 'Edits');
    await _edit(t, 'first');
    await _enter(t, 'quantity', '1');
    await _save(t);
    expect(find.textContaining('At least 30 kg'), findsOneWidget);
    expect((await repo.stock(_farm.id)).single.remaining, 20);
    await _enter(t, 'quantity', '1.2');
    await _save(t);
    final receipt = (await repo.stockHistory(_farm.id)).single;
    expect(receipt.quantity, 30);
    expect(receipt.purchaseQuantity, 1.2);
    expect(receipt.purchaseUnit, 'bags');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'historical removals have no editing actions and do not change stock',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo);
      final item = (await repo.stock(_farm.id)).single;
      await repo.removeStock(
        farmId: _farm.id,
        productId: item.id,
        quantity: 20,
        unit: 'kg',
        recordDate: storePlToday(),
        request: 'remove',
      );
      await _pump(t, repo);
      await _open(t, 'Edits');
      expect(_key('store-edit-entry-remove'), findsNothing);
      expect(_key('store-edit-entry-first'), findsOneWidget);
      expect(find.text('Edit removal'), findsNothing);
      expect((await repo.stock(_farm.id)).single.remaining, 30);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'stale revision stays unsaved and reload opens the current record',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo);
      await _pump(t, repo);
      await _open(t, 'Edits');
      await _edit(t, 'first');
      await repo.editPurchase(
        farmId: _farm.id,
        receiptId: 'first',
        quantity: 60,
        unit: 'kg',
        totalCost: 4200,
        recordDate: storePlToday(),
        expectedRevision: 0,
        request: 'concurrent-edit',
      );
      await _enter(t, 'quantity', '70');
      await _save(t);
      expect(
        find.text('This record changed. Reopen it and try again.'),
        findsOneWidget,
      );
      expect((await repo.stockHistory(_farm.id)).single.quantity, 60);
      await _reveal(t, find.text('Reload saved entries'));
      await t.tap(find.text('Reload saved entries'));
      await t.pumpAndSettle();
      await _edit(t, 'first');
      final field = t.widget<TextFormField>(_key('inventory-quantity'));
      expect(field.controller!.text, '60');
      await _enter(t, 'quantity', '70');
      await _save(t);
      expect((await repo.stockHistory(_farm.id)).single.quantity, 70);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'manager quantity edits hide prices and preserve the saved rate',
    (t) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919000000000',
      );
      await prefs.setString('aqualedger.demo.role.919000000000.v1', 'MANAGER');
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo);
      await _pump(t, repo);
      await _open(t, 'Edits');
      await _edit(t, 'first');
      expect(_key('inventory-total-price'), findsNothing);
      expect(_key('store-edit-adjusted-cost'), findsNothing);
      await _enter(t, 'quantity', '60');
      await _save(t);
      final receipt = (await repo.stockHistory(_farm.id)).single;
      expect(receipt.quantity, 60);
      expect(receipt.totalPrice, 4200);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('PL Purchase category includes saved PL entries', (t) async {
    final repo = InventoryRepository(demo: true);
    final pl = StorePlRepository(demo: true, inventory: repo);
    final id = await pl.save(
      StorePlRecord(
        farmId: _farm.id,
        date: storePlToday(),
        removing: false,
        purchasedPl: 1000,
        bonusPl: 100,
        eachPrice: '0.3',
        totalPrice: '300',
        transportationCharges: '0',
      ),
      'pl-purchase',
    );
    await _seedFeed(repo);
    await _pump(t, repo, pl: pl);
    await _open(t, 'Edits');
    await t.tap(find.byType(AquaDropdownFormField<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('PL Purchase').last);
    await t.pumpAndSettle();
    expect(_key('store-edit-entry-$id'), findsOneWidget);
    expect(_key('store-edit-entry-first'), findsNothing);
    await _edit(t, id);
    await _enter(t, 'purchased', '1200');
    await _save(t);
    expect((await pl.balance(_farm.id)).totalPl, 1300);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'owner price correction updates consumed pond costs and retained history',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _seedFeed(repo, consumed: 30);
      await _pump(t, repo, width: 320, scale: 1.5);
      expect(_text(t, 'observed-pond-cost'), '2100.0');
      await _open(t, 'Edits');
      await _edit(t, 'first');
      expect(_key('store-edit-brand'), findsNothing);
      expect(_key('purchase-edit-product-fixed'), findsOneWidget);
      await _enter(t, 'price', '2000');
      await _enter(t, 'quantity', '60');
      await _reveal(t, _key('inventory-total-price'));
      expect(
        t.widget<TextFormField>(_key('inventory-total-price')).controller!.text,
        '4800.00',
      );
      await _save(t);
      expect((await repo.stockHistory(_farm.id)).single.totalPrice, 4800);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(double.parse(_text(t, 'observed-pond-cost')), closeTo(2400, .01));
      expect(_text(t, 'observed-stock'), '30');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('unused feed edits allow brand, code and bag weight correction', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _seedFeed(repo);
    final original = (await repo.stockHistory(_farm.id)).single;
    await _pump(t, repo);
    await _open(t, 'Edits');
    await _edit(t, 'first');
    for (final prefix in ['store-brand-', 'Feed number-']) {
      final selector = storeDrop(prefix);
      await revealStore(t, selector, delta: -180);
      expect(
        t.widget<AquaDropdownFormField<String>>(selector).onChanged,
        isNotNull,
      );
      expect(
        find.descendant(
          of: selector,
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: selector,
          matching: find.byIcon(Icons.lock_outline_rounded),
        ),
        findsNothing,
      );
    }
    final weight = find.byType(AquaDropdownFormField<double>);
    await _reveal(t, weight);
    expect(
      t.widget<AquaDropdownFormField<double>>(weight).onChanged,
      isNotNull,
    );
    await _enter(t, 'quantity', '60');
    await _enter(t, 'price', '2000');
    await _save(t);
    expect(find.text('Edit Store entries'), findsOneWidget);
    final receipt = (await repo.stockHistory(_farm.id)).single;
    expect(receipt.data['brand'], original.data['brand']);
    expect(receipt.name, original.name);
    expect(receipt.packageWeight, original.packageWeight);
    expect(receipt.packageUnit, original.packageUnit);
    expect(receipt.quantity, 60);
    expect(receipt.totalPrice, 4800);
    expect(t.takeException(), isNull);
  });

  testWidgets('history edits use the same Store form and retain the category', (
    t,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      InventoryPurchase(
        farmId: _farm.id,
        category: 'Supplements',
        name: 'Vitamin mix',
        recordDate: storePlToday(),
        quantity: 8,
        unit: 'L',
        packageWeight: 2,
        packageUnit: 'bottles',
        price: 800,
      ),
      'vitamin',
    );
    await _pump(t, repo, width: 320, scale: 1.5);
    await _open(t, 'Edits');
    await _edit(t, 'vitamin');
    expect(find.byType(InventoryManageItemScreen), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Select Category'), findsOneWidget);
    expect(find.text('Product Package Type'), findsOneWidget);
    expect(find.text('Weight of One Bottle'), findsOneWidget);
    await _enter(t, 'quantity', '5');
    await _enter(t, 'price', '220');
    await _save(t);
    final receipt = (await repo.stockHistory(_farm.id)).single;
    expect(receipt.category, 'Supplements');
    expect(receipt.quantity, 10);
    expect(receipt.packageWeight, 2);
    expect(receipt.packageUnit, 'bottles');
    expect(receipt.totalPrice, 1100);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'used PL purchase permits unit price correction with bonus and transport fixed',
    (t) async {
      final repo = InventoryRepository(demo: true);
      final pl = StorePlRepository(demo: true, inventory: repo);
      final id = await pl.save(
        StorePlRecord(
          farmId: _farm.id,
          date: storePlToday(),
          removing: false,
          purchasedPl: 1000,
          bonusPl: 100,
          eachPrice: '0.3',
          totalPrice: '300',
          transportationCharges: '50',
        ),
        'pl',
      );
      await pl.remove(
        StorePlRemoval(
          farmId: _farm.id,
          date: storePlToday(),
          quantity: 110,
          eachPrice: '0.3',
          totalPrice: '33.00',
        ),
        'removed',
      );
      await _pump(t, repo, pl: pl, width: 320, scale: 1.5);
      await _open(t, 'Edits');
      await _edit(t, id);
      await _enter(t, 'each-price', '0.4');
      expect(
        t.widget<TextFormField>(_key('store-pl-total-price')).controller!.text,
        '400.00',
      );
      await _enter(t, 'each-price', '0.45');
      await _reveal(t, _key('store-pl-transport'));
      expect(
        t.widget<TextFormField>(_key('store-pl-transport')).enabled,
        isFalse,
      );
      await _save(t);
      expect(find.text('Edit Store entries'), findsOneWidget);
      final updated = (await pl.editHistory(
        _farm.id,
      )).firstWhere((row) => row.id == id);
      expect(updated.eachPrice, '0.45');
      expect(updated.totalPrice, '450.00');
      expect(updated.transportationCharges, '50.00');
      expect((await pl.balance(_farm.id)).remainingCost, '450.00');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'quantity-only edits retain exact unit rate across rounded totals',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: _farm.id,
          category: 'Other',
          name: 'Small amount',
          recordDate: storePlToday(),
          quantity: 3,
          unit: 'kg',
          price: 1,
        ),
        'small',
      );
      await _pump(t, repo);
      await _open(t, 'Edits');
      await _edit(t, 'small');
      await _enter(t, 'quantity', '2');
      expect(
        t.widget<TextFormField>(_key('inventory-price')).controller!.text,
        '0.67',
      );
      await _save(t);
      await _edit(t, 'small');
      await _enter(t, 'quantity', '3');
      expect(
        t.widget<TextFormField>(_key('inventory-price')).controller!.text,
        '1.00',
      );
      await _save(t);
      expect((await repo.stockHistory(_farm.id)).single.totalPrice, 1);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'legacy missing dates display clearly and linked PL removals stay hidden',
    (t) async {
      final repo = InventoryRepository(demo: true);
      await _pump(
        t,
        repo,
        entries: [
          StoreEditEntry({
            'id': 'legacy',
            'kind': 'purchase',
            'name': 'Legacy product',
            'category': 'Other',
            'quantity': 1,
            'unit': 'kg',
            'can_edit': true,
          }),
          StoreEditEntry({
            'id': 'linked',
            'kind': 'pl_removal',
            'name': 'Linked PL',
            'category': 'PL Purchase',
            'quantity': 100,
            'unit': 'PL',
            'record_date': seedDate(storePlToday()),
            'can_edit': false,
            'crop_linked': true,
          }),
        ],
      );
      await _open(t, 'Edits');
      expect(find.textContaining('Date not recorded'), findsOneWidget);
      expect(
        find.textContaining('Edit this stocking from its pond cycle.'),
        findsNothing,
      );
      expect(_key('store-edit-entry-linked'), findsNothing);
      expect(find.text('Edit Store entries'), findsOneWidget);
      await _edit(t, 'legacy');
      expect(_key('store-date-Other'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
