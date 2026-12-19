import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/store_product_name_field.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _farm = FarmChoice('farm', 'Blue Farm');
Finder _key(String value) => find.byKey(ValueKey(value));

class _HistoryHome extends ConsumerWidget {
  const _HistoryHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep both caches alive while the editor is above the history page.
    final stock = ref.watch(inventoryStockProvider(_farm.id));
    final history = ref.watch(storeStockHistoryProvider(_farm.id));
    return Scaffold(
      body: Column(
        children: [
          Text(
            stock.asData?.value
                    .map((item) => inventoryNumber(item.remaining))
                    .join(',') ??
                '',
            key: const ValueKey('cached-stock'),
          ),
          Text(
            history.asData?.value
                    .map((row) => '${row.id}:${inventoryNumber(row.quantity)}')
                    .join(';') ??
                '',
            key: const ValueKey('cached-purchases'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const StoreStockHistoryScreen(farm: _farm),
              ),
            ),
            child: const Text('Open purchase history'),
          ),
        ],
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  InventoryRepository repo, {
  double width = 390,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repo),
        storePlRepositoryProvider.overrideWithValue(
          StorePlRepository(demo: true, inventory: repo),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        applicationCatalogProvider.overrideWith((ref) async => []),
        localTreatmentProductsProvider.overrideWith((ref) async => []),
      ],
      child: MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const _HistoryHome(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open purchase history'));
  await tester.pumpAndSettle();
}

Future<void> _reveal(
  WidgetTester tester,
  Finder finder, {
  double delta = 160,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> _openDetails(WidgetTester tester, String receipt) async {
  final row = _key('purchase-row-$receipt');
  await _reveal(tester, row);
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(_key('purchase-detail-sheet'), findsOneWidget);
}

Future<void> _openEdit(WidgetTester tester, String receipt) async {
  await _openDetails(tester, receipt);
  await _reveal(tester, _key('purchase-detail-edit'));
  await tester.tap(_key('purchase-detail-edit'));
  await tester.pumpAndSettle();
  expect(_key('purchase-detail-sheet'), findsNothing);
  expect(find.byType(InventoryManageItemScreen), findsOneWidget);
  expect(_key('save-purchase-edit'), findsOneWidget);
}

Future<String> _fieldText(WidgetTester tester, String name) async {
  final field = _key('inventory-$name');
  await _reveal(tester, field);
  return tester.widget<TextFormField>(field).controller!.text;
}

Future<void> _enter(WidgetTester tester, String name, String value) async {
  final field = _key('inventory-$name');
  await _reveal(tester, field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.tap(_key('save-purchase-edit'));
  await tester.pumpAndSettle();
  // Allow the previous route's confirmation to finish before immediately
  // reopening an editor whose fixed Save button occupies the same area.
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

Future<void> _feed(
  InventoryRepository repo,
  String receipt, {
  double quantity = 2,
  String unit = 'bags',
  double price = 1750,
}) => repo.purchase(
  InventoryPurchase(
    farmId: _farm.id,
    category: 'Feed',
    name: 'Avanti',
    brand: 'Avanti',
    feedCode: '2',
    recordDate: storePlToday().subtract(const Duration(days: 1)),
    quantity: quantity,
    unit: unit,
    packageWeight: 25,
    packageUnit: 'bags',
    price: price,
  ),
  receipt,
);

Future<void> _manager() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('aqualedger.demo.account-phone.v1', '+919000000000');
  await prefs.setString('aqualedger.demo.role.919000000000.v1', 'MANAGER');
}

Future<void> _captureDeletePopup(WidgetTester tester, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_DELETE_PURCHASE'] != '1') return;
  await tester.runAsync(() async {
    final fonts = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(
        Future.value(
          ByteData.sublistView(
            await File('assets/fonts/NotoSans-$weight.ttf').readAsBytes(),
          ),
        ),
      );
    }
    await fonts.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ).readAsBytes(),
        ),
      ),
    );
    await icons.load();
  });
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find
        .ancestor(
          of: _key('purchase-detail-sheet'),
          matching: find.byType(RepaintBoundary),
        )
        .first,
  );
  await tester.runAsync(() async {
    final picture = await boundary.toImage(pixelRatio: 2);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(
      '../../preview/store-purchase-deletion-implemented',
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'popup opens original feed form and changes only the selected receipt',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(repo, 'first');
      await _feed(repo, 'second', quantity: 1, price: 1900);
      await _pump(tester, repo);
      await _openEdit(tester, 'first');

      expect(await _fieldText(tester, 'quantity'), '2');
      expect(find.text('Number of Avanthi 2 Bags Purchased'), findsOneWidget);
      expect(_key('Weight of one bag (kg)-25.0'), findsOneWidget);
      await _reveal(tester, _key('store-brand-Avanti'), delta: -160);
      expect(_key('store-brand-Avanti'), findsOneWidget);
      expect(_key('Feed number-2'), findsOneWidget);
      expect(double.parse(await _fieldText(tester, 'price')), 1750);
      expect(_key('store-mode-true'), findsNothing);

      await _enter(tester, 'quantity', '3');
      await _save(tester);
      expect(find.byType(StoreStockHistoryScreen), findsOneWidget);
      expect(find.byType(InventoryManageItemScreen), findsNothing);
      final rows = await repo.stockHistory(_farm.id);
      expect(rows.firstWhere((row) => row.id == 'first').quantity, 75);
      expect(rows.firstWhere((row) => row.id == 'first').totalPrice, 5250);
      expect(rows.firstWhere((row) => row.id == 'second').quantity, 25);
      expect(rows.firstWhere((row) => row.id == 'second').totalPrice, 1900);
      expect(
        find.descendant(
          of: _key('purchase-row-first'),
          matching: find.text('75 kg'),
        ),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('cached-stock')).data, '100');
      expect(
        tester.widget<Text>(_key('cached-purchases')).data,
        contains('first:75'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('packaged purchase restores product, original units and price', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      InventoryPurchase(
        farmId: _farm.id,
        category: 'Probiotics',
        name: 'Pond balance',
        recordDate: storePlToday(),
        quantity: 4,
        unit: 'packets',
        packageWeight: .5,
        packageUnit: 'packets',
        price: 800,
      ),
      'probiotic',
    );
    await _pump(tester, repo);
    await _openEdit(tester, 'probiotic');
    expect(
      tester
          .widget<StoreProductNameField>(find.byType(StoreProductNameField))
          .controller
          .text,
      'Pond Balance',
    );
    expect(await _fieldText(tester, 'quantity'), '4');
    expect(_key('Enter in-kg'), findsOneWidget);
    expect(find.text('Product Package Type'), findsOneWidget);
    expect(double.parse(await _fieldText(tester, 'weight')), .5);
    expect(double.parse(await _fieldText(tester, 'price')), 200);
    expect(await _fieldText(tester, 'total-price'), '800.00');
    await _enter(tester, 'price', '225');
    expect(await _fieldText(tester, 'total-price'), '900.00');
    await _save(tester);
    final row = (await repo.stockHistory(_farm.id)).single;
    expect(row.purchaseQuantity, 4);
    expect(row.purchaseUnit, 'packets');
    expect(row.quantity, 2);
    expect(row.packageWeight, .5);
    expect(row.totalPrice, 900);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fractional feed quantities round an edited price to rupees', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'fractional', quantity: 2.5, unit: 'kg');
    await _pump(tester, repo);
    await _openEdit(tester, 'fractional');
    await _enter(tester, 'price', '1750.05');
    await _reveal(tester, find.text('Purchase cost'));
    expect(find.text('₹175.01'), findsOneWidget);
    await _save(tester);
    expect(find.byType(InventoryManageItemScreen), findsNothing);
    final row = (await repo.stockHistory(_farm.id)).single;
    expect(row.quantity, 2.5);
    expect(row.totalPrice, 175.01);
    expect((await repo.editHistory(_farm.id)).single.revision, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rounded stock conversion preserves the original package rate', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await repo.purchase(
      InventoryPurchase(
        farmId: _farm.id,
        category: 'Probiotics',
        name: 'Rounded packet weight',
        recordDate: storePlToday(),
        quantity: .1,
        unit: 'packets',
        packageWeight: .125,
        packageUnit: 'packets',
        price: .10,
      ),
      'rounded-package',
    );
    final original = (await repo.stockHistory(_farm.id)).single;
    expect(original.quantity, .013);
    expect(original.totalPrice, .10);
    await _pump(tester, repo);
    await _openEdit(tester, 'rounded-package');
    expect(await _fieldText(tester, 'quantity'), '0.1');
    expect(await _fieldText(tester, 'price'), '1.00');
    expect(await _fieldText(tester, 'total-price'), '0.10');
    await _save(tester);
    final saved = (await repo.stockHistory(_farm.id)).single;
    expect(saved.quantity, .013);
    expect(saved.totalPrice, .10);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'packaged quantity-only edits retain the exact saved rate behind its display',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(
        InventoryPurchase(
          farmId: _farm.id,
          category: 'Probiotics',
          name: 'Fractional packet price',
          recordDate: storePlToday(),
          quantity: 3,
          unit: 'packets',
          packageWeight: .5,
          packageUnit: 'packets',
          price: 1,
        ),
        'fractional-packets',
      );
      await _pump(tester, repo);
      await _openEdit(tester, 'fractional-packets');
      expect(
        double.parse(await _fieldText(tester, 'price')),
        closeTo(1 / 3, .000001),
      );
      expect(await _fieldText(tester, 'total-price'), '1.00');

      await _enter(tester, 'quantity', '2');
      expect(await _fieldText(tester, 'total-price'), '0.67');
      await _save(tester);
      expect((await repo.stockHistory(_farm.id)).single.totalPrice, .67);

      await _openEdit(tester, 'fractional-packets');
      await _enter(tester, 'quantity', '3');
      expect(await _fieldText(tester, 'total-price'), '1.00');
      await _save(tester);
      final purchase = (await repo.stockHistory(_farm.id)).single;
      expect(purchase.purchaseQuantity, 3);
      expect(purchase.purchaseUnit, 'packets');
      expect(purchase.quantity, 1.5);
      expect(purchase.totalPrice, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unused purchase permits bag corrections while quantity edits keep price and cost aligned',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(repo, 'bag-weight');
      await _pump(tester, repo);
      await _openEdit(tester, 'bag-weight');
      final selector = _key('Weight of one bag (kg)-25.0');
      await _reveal(tester, selector);
      expect(
        tester.widget<AquaDropdownFormField<double>>(selector).onChanged,
        isNotNull,
      );
      await tester.tap(selector);
      await tester.pumpAndSettle();
      expect(find.text('10').last.hitTestable(), findsOneWidget);
      await tester.tap(find.text('25').last);
      await tester.pumpAndSettle();
      expect(double.parse(await _fieldText(tester, 'price')), 1750);
      await _enter(tester, 'quantity', '3');
      await _save(tester);
      expect(find.byType(InventoryManageItemScreen), findsNothing);
      final row = (await repo.stockHistory(_farm.id)).single;
      expect(row.quantity, 75);
      expect(row.purchaseQuantity, 3);
      expect(row.purchaseUnit, 'bags');
      expect(row.packageWeight, 25);
      expect(row.totalPrice, 5250);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unused Feed corrections preserve quantities and the exact saved rate',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(
        repo,
        'feed-product-correction',
        quantity: 3,
        unit: 'kg',
        price: 8.33,
      );
      final original = (await repo.editHistory(_farm.id)).single;
      expect(original.totalCost, 1);
      expect(original.canEditProduct, isTrue);
      await _pump(tester, repo);
      await _openEdit(tester, 'feed-product-correction');
      expect(await _fieldText(tester, 'quantity'), '3');
      expect(
        double.parse(await _fieldText(tester, 'price')),
        closeTo(25 / 3, .000001),
      );
      expect(await _fieldText(tester, 'total-price'), '1.00');

      final feedNumber = _key('Feed number-2');
      await _reveal(tester, feedNumber, delta: -160);
      expect(
        tester.widget<AquaDropdownFormField<String>>(feedNumber).onChanged,
        isNotNull,
      );
      await tester.tap(feedNumber);
      await tester.pumpAndSettle();
      await tester.tap(find.text('3').last);
      await tester.pumpAndSettle();
      await _save(tester);

      final saved = (await repo.editHistory(_farm.id)).single;
      expect(saved.feedCode, '3');
      expect(saved.quantity, 3);
      expect(saved.totalCost, 1);
      expect(saved.data['unit_cost'], original.data['unit_cost']);
      expect(saved.revision, 1);
      final stock = (await repo.stock(
        _farm.id,
      )).where((item) => item.remaining > 0).toList();
      expect(stock, hasLength(1));
      expect(stock.single.feedCode, '3');
      expect(stock.single.remaining, 3);
      expect((await repo.stockHistory(_farm.id)).single.totalPrice, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('quantity edits preserve fractional rates across reopening', (
    tester,
  ) async {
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
    await _pump(tester, repo);
    await _openEdit(tester, 'small');
    await _enter(tester, 'quantity', '2');
    await _save(tester);
    expect((await repo.stockHistory(_farm.id)).single.totalPrice, .67);
    await _openEdit(tester, 'small');
    expect(await _fieldText(tester, 'quantity'), '2');
    await _enter(tester, 'quantity', '3');
    await _save(tester);
    expect((await repo.stockHistory(_farm.id)).single.totalPrice, 1);
    expect((await repo.stock(_farm.id)).single.remainingValue, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('feed summary retains the exact corrected purchase total', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'corrected-total', quantity: 3, price: 500);
    await repo.editPurchase(
      farmId: _farm.id,
      receiptId: 'corrected-total',
      quantity: 3,
      unit: 'bags',
      totalCost: 1500.05,
      recordDate: storePlToday(),
      expectedRevision: 0,
      request: 'correct-total-price',
    );
    await _pump(tester, repo);
    await _openEdit(tester, 'corrected-total');
    await _reveal(tester, find.text('Purchase cost'));
    expect(find.text('₹1,500.05'), findsOneWidget);
    expect(find.text('₹1,500.06'), findsNothing);

    await _enter(tester, 'quantity', '6');
    await _reveal(tester, find.text('Purchase cost'));
    expect(find.text('₹3,000.10'), findsOneWidget);
    expect(find.text('₹3,000.12'), findsNothing);
    await _save(tester);
    expect(find.byType(InventoryManageItemScreen), findsNothing);
    final row = (await repo.stockHistory(_farm.id)).single;
    expect(row.quantity, 150);
    expect(row.totalPrice, 3000.10);
    expect((await repo.editHistory(_farm.id)).single.revision, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('used purchases lock product details and reject smaller stock', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'used');
    final product = (await repo.stock(_farm.id)).single;
    await repo.removeStock(
      farmId: _farm.id,
      productId: product.id,
      quantity: 30,
      unit: 'kg',
      recordDate: storePlToday(),
      request: 'used-stock',
    );
    await _pump(tester, repo);
    await _openEdit(tester, 'used');
    await _reveal(tester, _key('store-brand-Avanti'));
    expect(
      tester
          .widget<AquaDropdownFormField<String>>(_key('store-brand-Avanti'))
          .onChanged,
      isNull,
    );
    await _enter(tester, 'quantity', '1');
    await _reveal(tester, _key('Feed number-2'), delta: -160);
    for (final key in ['store-brand-Avanti', 'Feed number-2']) {
      await _reveal(tester, _key(key), delta: -160);
      expect(
        find.descendant(
          of: _key(key),
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: _key(key),
          matching: find.byIcon(Icons.lock_outline_rounded),
        ),
        findsOneWidget,
      );
    }
    await _save(tester);
    expect(_key('save-purchase-edit'), findsOneWidget);
    expect((await repo.stockHistory(_farm.id)).single.quantity, 50);
    expect((await repo.stock(_farm.id)).single.remaining, 20);
    await _enter(tester, 'quantity', '1.2');
    await _save(tester);
    expect(find.byType(InventoryManageItemScreen), findsNothing);
    expect((await repo.stockHistory(_farm.id)).single.quantity, 30);
    expect((await repo.stock(_farm.id)).single.remaining, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manager can edit own quantity without accessing prices', (
    tester,
  ) async {
    await _manager();
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'own');
    await _pump(tester, repo);
    await _openEdit(tester, 'own');
    await _enter(tester, 'quantity', '3');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(_key('inventory-price'), findsNothing);
    expect(_key('inventory-total-price'), findsNothing);
    expect(find.text('Price of each bag'), findsNothing);
    await _save(tester);
    final row = (await repo.stockHistory(_farm.id)).single;
    expect(row.quantity, 75);
    expect(row.totalPrice, 5250);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manager cannot edit another account purchase from its popup', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'owner-purchase');
    await _manager();
    await _pump(tester, repo);
    await _openDetails(tester, 'owner-purchase');
    await tester.drag(_key('purchase-detail-scroll'), const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(_key('purchase-detail-edit'), findsNothing);
    expect((await repo.stockHistory(_farm.id)).single.quantity, 50);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving prefilled purchase form does not save changes', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'cancelled');
    await _pump(tester, repo);
    await _openEdit(tester, 'cancelled');
    await _enter(tester, 'quantity', '8');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(StoreStockHistoryScreen), findsOneWidget);
    final row = (await repo.stockHistory(_farm.id)).single;
    expect(row.quantity, 50);
    expect(row.totalPrice, 3500);
    expect((await repo.editHistory(_farm.id)).single.revision, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase editor saves on a small phone with larger text', (
    tester,
  ) async {
    final repo = InventoryRepository(demo: true);
    await _feed(repo, 'small-phone');
    await _pump(tester, repo, width: 320, textScale: 1.5);
    await _openEdit(tester, 'small-phone');
    await _enter(tester, 'quantity', '3');
    await _reveal(tester, _key('inventory-price'));
    expect(double.parse(await _fieldText(tester, 'price')), 1750);
    await _save(tester);
    expect(find.byType(InventoryManageItemScreen), findsNothing);
    expect((await repo.stockHistory(_farm.id)).single.quantity, 75);
    expect((await repo.stockHistory(_farm.id)).single.totalPrice, 5250);
    expect(tester.takeException(), isNull);
  });
  for (final size in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'unused purchase has Delete Purchase to the left of Edit and cancellation preserves it at ${size.$1}',
      (tester) async {
        final repo = InventoryRepository(demo: true);
        await _feed(repo, 'duplicate', quantity: 10, unit: 'kg');
        await _feed(repo, 'other', quantity: 10, unit: 'kg');
        await _pump(tester, repo, width: size.$1, textScale: size.$2);
        await _openDetails(tester, 'duplicate');
        final delete = _key('purchase-detail-delete');
        final edit = _key('purchase-detail-edit');
        expect(delete, findsOneWidget);
        expect(
          tester.getCenter(delete).dx,
          lessThan(tester.getCenter(edit).dx),
        );
        await _captureDeletePopup(tester, 'unused-purchase-${size.$1.toInt()}');
        await tester.tap(delete);
        await tester.pumpAndSettle();
        expect(find.text('Delete Purchase?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await repo.stockHistory(_farm.id), hasLength(2));
        await tester.tap(delete);
        await tester.pumpAndSettle();
        await tester.tap(_key('confirm-delete-purchase'));
        await tester.pumpAndSettle();
        expect(_key('purchase-detail-sheet'), findsNothing);
        expect(_key('purchase-row-duplicate'), findsNothing);
        expect(_key('purchase-row-other'), findsOneWidget);
        expect((await repo.stock(_farm.id)).single.remaining, 10);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(_key('cached-stock')).data, '10');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'used receipt hides Delete Purchase even when another lot of the same product is unused',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(repo, 'used', quantity: 10, unit: 'kg');
      await _feed(repo, 'unused', quantity: 10, unit: 'kg');
      final item = (await repo.stock(_farm.id)).single;
      await repo.removeStock(
        farmId: _farm.id,
        productId: item.id,
        quantity: 1,
        unit: 'kg',
        request: 'consumed',
      );
      await _pump(tester, repo);
      await _openDetails(tester, 'used');
      expect(_key('purchase-detail-delete'), findsNothing);
      expect(_key('purchase-detail-edit'), findsOneWidget);
      await _captureDeletePopup(tester, 'used-purchase-390');
      await tester.tap(_key('purchase-detail-close'));
      await tester.pumpAndSettle();
      await _openDetails(tester, 'unused');
      expect(_key('purchase-detail-delete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'stock consumed after opening the popup blocks deletion and hides its stale action',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(repo, 'race', quantity: 10, unit: 'kg');
      await _pump(tester, repo);
      await _openDetails(tester, 'race');
      await tester.tap(_key('purchase-detail-delete'));
      await tester.pumpAndSettle();
      final item = (await repo.stock(_farm.id)).single;
      await repo.removeStock(
        farmId: _farm.id,
        productId: item.id,
        quantity: 1,
        unit: 'kg',
        request: 'concurrent-use',
      );
      await tester.tap(_key('confirm-delete-purchase'));
      await tester.pumpAndSettle();
      expect(_key('purchase-detail-sheet'), findsOneWidget);
      expect(_key('purchase-detail-delete-error'), findsOneWidget);
      expect(_key('purchase-detail-delete'), findsNothing);
      expect((await repo.stock(_farm.id)).single.remaining, 9);
      expect(await repo.stockHistory(_farm.id), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a stale purchase revision stays intact and can be retried after refresh',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await _feed(repo, 'stale', quantity: 10, unit: 'kg');
      await _pump(tester, repo);
      await _openDetails(tester, 'stale');
      await repo.editPurchase(
        farmId: _farm.id,
        receiptId: 'stale',
        quantity: 11,
        unit: 'kg',
        recordDate: storePlToday(),
        expectedRevision: 0,
        request: 'concurrent-edit',
      );
      await tester.tap(_key('purchase-detail-delete'));
      await tester.pumpAndSettle();
      await tester.tap(_key('confirm-delete-purchase'));
      await tester.pumpAndSettle();
      expect(_key('purchase-detail-delete-error'), findsOneWidget);
      expect((await repo.stock(_farm.id)).single.remaining, 11);
      await tester.tap(_key('purchase-detail-delete'));
      await tester.pumpAndSettle();
      await tester.tap(_key('confirm-delete-purchase'));
      await tester.pumpAndSettle();
      expect(await repo.stockHistory(_farm.id), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'an unused PL purchase is deleted from its detail popup and balance',
    (tester) async {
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
        'delete-pl-ui',
      );
      await _pump(tester, repo);
      await _openDetails(tester, id);
      await tester.tap(_key('purchase-detail-delete'));
      await tester.pumpAndSettle();
      await tester.tap(_key('confirm-delete-purchase'));
      await tester.pumpAndSettle();
      expect(_key('purchase-detail-sheet'), findsNothing);
      expect((await pl.balance(_farm.id)).totalPl, 0);
      expect((await pl.balance(_farm.id)).remainingCost, '0.00');
      expect(tester.takeException(), isNull);
    },
  );
}
