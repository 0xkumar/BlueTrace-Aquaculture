import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_product_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _farm = FarmChoice('farm', 'Bluewater Farm');
const _categories = [
  'Feed',
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'Other',
];

InventoryItem _product(
  String id,
  String name,
  String category,
  double remaining, {
  String unit = 'kg',
  double? weight,
  String? pack,
  String? brand,
  String? code,
  double? purchased,
  double? restock,
  double? value,
  bool archived = false,
}) => InventoryItem({
  'id': id,
  'farm_id': _farm.id,
  'name': name,
  'category': category,
  'unit': unit,
  'remaining': remaining,
  'total': restock ?? remaining * 1.5,
  'purchased_total': purchased ?? remaining * 2,
  'remaining_value': ?value,
  'package_weight': ?weight,
  'package_unit': ?pack,
  'brand': ?brand,
  'feed_code': ?code,
  if (archived) 'archived_at': '2026-10-29T10:00:00Z',
});

// Representative store products with saved package sizes, codes and values.
final _previewStock = [
  _product(
    'feed3',
    'Avanti · No. 3',
    'Feed',
    1200,
    weight: 25,
    pack: 'bags',
    brand: 'Avanti',
    code: '3',
    purchased: 2400,
    restock: 1600,
    value: 72000,
  ),
  _product(
    'feed3sp',
    'Avanti · No. 3SP',
    'Feed',
    800,
    weight: 25,
    pack: 'bags',
    brand: 'Avanti',
    code: '3SP',
    purchased: 1600,
    restock: 1000,
    value: 52000,
  ),
  _product(
    'cp',
    'CP · No. 7703-S',
    'Feed',
    400,
    weight: 25,
    pack: 'bags',
    brand: 'CP',
    code: '7703-S',
    purchased: 800,
    restock: 600,
    value: 24000,
  ),
  _product(
    'bact',
    'avanti bact',
    'Probiotics',
    15,
    weight: 1,
    pack: 'packets',
    purchased: 40,
    restock: 25,
    value: 2250,
  ),
  _product(
    'probiotic',
    'pond probiotic',
    'Probiotics',
    8,
    weight: 1,
    pack: 'packets',
    purchased: 20,
    restock: 12,
    value: 1600,
  ),
  _product(
    'mineral',
    'mineral mix',
    'Minerals',
    80,
    weight: 25,
    pack: 'bags',
    purchased: 200,
    restock: 120,
    value: 4000,
  ),
  _product(
    'calcium',
    'calcium blend',
    'Minerals',
    50,
    weight: 25,
    pack: 'bags',
    purchased: 100,
    restock: 60,
    value: 2750,
  ),
  _product(
    'chemical',
    'pond disinfectant',
    'Chemicals',
    20,
    unit: 'L',
    purchased: 40,
    restock: 25,
    value: 3000,
  ),
  _product(
    'vitamin',
    'vitamin mix',
    'Supplements',
    5,
    weight: 1,
    pack: 'packets',
    purchased: 12,
    restock: 9,
    value: 1250,
  ),
  _product(
    'other',
    'zeolite granules',
    'Other',
    75,
    weight: 25,
    pack: 'bags',
    purchased: 120,
    restock: 100,
    value: 3750,
  ),
];

Finder _key(String value) => find.byKey(ValueKey(value), skipOffstage: false);
Finder get _stockScrollable => find
    .descendant(
      of: _key('inventory-stock-list'),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _pumpStock(
  WidgetTester tester, {
  List<InventoryItem>? stock,
  String? initialCategory,
  StorePlBalance plBalance = const StorePlBalance.empty(),
  StoreAccess access = const StoreAccess(canAdd: true, canRemove: true),
  double width = 390,
  double scale = 1,
  bool boldText = false,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storePlBalanceProvider(_farm.id).overrideWith((ref) async => plBalance),
        seedFarmsProvider.overrideWith((ref) async => const [_farm]),
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        inventoryStockProvider(
          _farm.id,
        ).overrideWith((ref) async => stock ?? _previewStock),
        storeStockHistoryProvider(
          _farm.id,
        ).overrideWith((ref) async => <StoreStockAddition>[]),
        storeEditHistoryProvider(_farm.id).overrideWith((ref) async => []),
        storeAccessProvider(_farm.id).overrideWith((ref) async => access),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              boldText: boldText,
            ),
            child: child!,
          ),
          home: InventoryWarehouseScreen(
            farm: _farm,
            initialCategory: initialCategory,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _showProduct(WidgetTester tester, String id) async {
  final row = _key('warehouse-product-$id');
  await tester.scrollUntilVisible(row, 160, scrollable: _stockScrollable);
  await Scrollable.ensureVisible(
    tester.element(_key('warehouse-product-name-$id')),
    alignment: .4,
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final category in [
    'Probiotics',
    'Minerals',
    'Chemicals',
    'Supplements',
  ]) {
    test('$category liquid packages use recorded bottle and drum sizes', () {
      for (final (pack, size, count, description) in [
        ('bottles', 5.0, '4 Bottles', '5 L per bottle'),
        ('drums', 10.0, '2 Drums', '10 L per drum'),
        ('cans', 2.0, '10 Cans', '2 L per can'),
      ]) {
        final item = _product(
          'liquid-$pack',
          'Liquid treatment',
          category,
          20,
          unit: 'L',
          weight: size,
          pack: pack,
        );
        expect(stockPackageCount(item, item.remaining), count);
        expect(stockPackageDescription(item), description);
      }
    });
  }

  test('liquid package equivalents handle fractional and zero balances', () {
    final item = _product(
      'fractional-liquid',
      'Liquid cleanser',
      'Chemicals',
      7.5,
      unit: 'L',
      weight: 5,
      pack: 'bottles',
    );
    expect(stockPackageCount(item, item.remaining), '1.5 Bottles');
    expect(stockPackageCount(item, 0), '0 Bottles');
  });

  test('missing or invalid liquid pack sizes never invent a count', () {
    for (final size in [null, 0.0, -1.0, double.nan, double.infinity]) {
      final item = _product(
        'missing-pack',
        'Older chemical',
        'Chemicals',
        20,
        unit: 'L',
        weight: size,
        pack: 'bottles',
      );
      expect(stockPackageCount(item, item.remaining), isNull);
    }
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5), (768.0, 1.0)]) {
    testWidgets('chemical packs stay clear at $width / $scale text', (
      tester,
    ) async {
      await _pumpStock(
        tester,
        width: width,
        scale: scale,
        stock: [
          _product(
            'chemical-bags',
            'Powder treatment',
            'Chemicals',
            100,
            weight: 25,
            pack: 'bags',
          ),
          _product(
            'chemical-bottles',
            'Liquid treatment',
            'Chemicals',
            20,
            unit: 'L',
            weight: 5,
            pack: 'bottles',
          ),
          _product(
            'chemical-drums',
            'Liquid conditioner',
            'Chemicals',
            400,
            unit: 'L',
            weight: 200,
            pack: 'drums',
          ),
          _product(
            'chemical-legacy',
            'Legacy liquid',
            'Chemicals',
            10,
            unit: 'L',
          ),
        ],
      );
      for (final (id, description, quantity, packages) in [
        ('chemical-bags', '25 kg per bag', '100 kg', '4 Bags'),
        ('chemical-bottles', '5 L per bottle', '20 L', '4 Bottles'),
        ('chemical-drums', '200 L per drum', '400 L', '2 Drums'),
        ('chemical-legacy', 'Pack size unavailable', '10 L', null),
      ]) {
        await _showProduct(tester, id);
        final row = _key('warehouse-product-$id');
        expect(
          find.descendant(of: row, matching: find.text(description)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text(quantity)),
          findsOneWidget,
        );
        if (packages != null) {
          expect(
            find.descendant(of: row, matching: find.text(packages)),
            findsOneWidget,
          );
        } else {
          expect(
            find.descendant(of: row, matching: find.textContaining('Bottles')),
            findsNothing,
          );
        }
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets(
    'Store value includes PL carrying cost before rounding and stays stable when filtered',
    (tester) async {
      await _pumpStock(
        tester,
        stock: [_product('feed', 'Feed product', 'Feed', 10, value: 150.25)],
        plBalance: const StorePlBalance(
          purchasedPl: 100,
          bonusPl: 10,
          remainingCost: '10.75',
        ),
      );
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹161');
      await tester.enterText(_key('inventory-search'), 'Feed');
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹161');
      expect(_key('warehouse-pl-stock'), findsNothing);
      await tester.enterText(_key('inventory-search'), 'PL');
      await tester.pumpAndSettle();
      expect(_key('warehouse-pl-stock'), findsOneWidget);
      await tester.ensureVisible(find.text('110'));
      await tester.pumpAndSettle();
      expect(find.text('110'), findsOneWidget);
      expect(find.text('Vannamei Pl'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PL stock remains visible to a manager without exposing values', (
    tester,
  ) async {
    await _pumpStock(
      tester,
      stock: [],
      initialCategory: 'PL Purchase',
      access: const StoreAccess(canAdd: true, canRemove: false),
      plBalance: const StorePlBalance(
        purchasedPl: 100,
        bonusPl: 10,
        remainingCost: '123.75',
      ),
    );
    expect(find.text('110'), findsOneWidget);
    expect(find.text('Vannamei Pl'), findsOneWidget);
    expect(find.textContaining('Stock value:'), findsNothing);
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
    expect(tester.takeException(), isNull);
  });

  test(
    'warehouse package equivalents use at most one decimal and capitalized units',
    () {
      final bags = _product(
        'bags',
        'Feed',
        'Feed',
        208,
        weight: 25,
        pack: 'bags',
      );
      final packets = _product(
        'packets',
        'Probiotic',
        'Probiotics',
        4.165,
        weight: .5,
        pack: 'packets',
      );
      expect(stockPackageCount(bags, bags.remaining), '8.3 Bags');
      expect(stockPackageCount(packets, packets.remaining), '8.3 Packets');
      expect(stockPackageCount(bags, 200), '8 Bags');
    },
  );

  testWidgets('All opens six category tables in the approved order', (
    tester,
  ) async {
    await _pumpStock(tester);
    expect(
      tester
          .widget<InventoryStockView>(find.byType(InventoryStockView))
          .category,
      'All',
    );
    expect(_key('inventory-search'), findsOneWidget);
    expect(_key('warehouse-category-filter'), findsNothing);
    expect(find.text('Store value'), findsOneWidget);
    expect(
      tester.widget<Text>(_key('warehouse-store-value')).data,
      '₹1,66,600',
    );
    expect(_key('warehouse-available-summary'), findsNothing);
    expect(_key('warehouse-show-out-of-stock'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('Full stock breakdown'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Across all categories'), findsOneWidget);
    final headings = <double>[];
    for (final category in _categories) {
      final section = _key('warehouse-category-section-$category');
      await tester.scrollUntilVisible(
        section,
        140,
        scrollable: _stockScrollable,
      );
      await Scrollable.ensureVisible(tester.element(section), alignment: 0);
      await tester.pumpAndSettle();
      final table = _key('warehouse-table-$category');
      expect(table, findsOneWidget);
      final header = _key('warehouse-table-header-$category');
      expect(
        find.descendant(
          of: header,
          matching: find.text(category == 'Other' ? 'Others' : category),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: header, matching: find.text('Product')),
        findsNothing,
      );
      expect(find.byType(ExpansionTile), findsNothing);
      expect(
        find.descendant(of: table, matching: find.text('Purchased')),
        findsNothing,
      );
      final offset = tester
          .state<ScrollableState>(_stockScrollable)
          .position
          .pixels;
      headings.add(offset + tester.getTopLeft(section).dy);
    }
    expect(headings, orderedEquals([...headings]..sort()));
    expect(headings.toSet(), hasLength(_categories.length));
    expect(
      find.descendant(
        of: _key('warehouse-category-section-Other'),
        matching: find.text('Others'),
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Add a Store Record'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'category links combine with search and clear without stale results',
    (tester) async {
      await _pumpStock(tester, initialCategory: 'Probiotics');
      expect(_key('warehouse-category-filter'), findsNothing);
      await tester.enterText(_key('inventory-search'), '  POND  ');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-probiotic'), findsOneWidget);
      expect(_key('warehouse-product-bact'), findsNothing);
      expect(_key('warehouse-category-section-Feed'), findsNothing);
      await tester.enterText(_key('inventory-search'), 'missing product');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-probiotic'), findsNothing);
      expect(_key('warehouse-clear-filters'), findsOneWidget);
      await tester.tap(_key('warehouse-clear-filters'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InventoryStockView>(find.byType(InventoryStockView))
            .category,
        'Probiotics',
      );
      expect(
        tester.widget<TextField>(_key('inventory-search')).controller!.text,
        isEmpty,
      );
      await tester.enterText(_key('inventory-search'), 'pond disinfectant');
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-chemical'), findsNothing);
      expect(find.text('No products match your search.'), findsOneWidget);
      expect(_key('warehouse-product-probiotic'), findsNothing);
      await tester.enterText(_key('inventory-search'), 'avanti bact');
      await tester.pumpAndSettle();
      expect(find.text('Avanti Bact'), findsOneWidget);
      await tester.tap(_key('inventory-search-clear'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-feed3'), findsNothing);
      expect(_key('warehouse-product-probiotic'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'table keeps package quantities and prices while names open purchases',
    (tester) async {
      final stock = [
        _product(
          'bag25',
          'Avanti Feed 3SP',
          'Feed',
          35,
          weight: 25,
          pack: 'bags',
          brand: 'Avanti',
          code: '3SP',
          value: 2100,
        ),
        _product(
          'bag10',
          'Avanti Feed 3SP',
          'Feed',
          10,
          weight: 10,
          pack: 'bags',
          brand: 'Avanti',
          code: '3SP',
          value: 650,
        ),
        _product(
          'liquid',
          'pond cleanser',
          'Chemicals',
          20,
          unit: 'L',
          value: 1500.25,
        ),
        _product('powder', 'chlorine powder', 'Chemicals', 10, value: 259.5),
      ];
      await _pumpStock(tester, stock: stock);
      for (final (id, quantity, packages) in [
        ('bag25', '35 kg', '1.4 Bags'),
        ('bag10', '10 kg', '1 Bags'),
      ]) {
        final row = _key('warehouse-product-$id');
        expect(
          find.descendant(of: row, matching: find.text(quantity)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text(packages)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('Avanthi · No. 3SP')),
          findsOneWidget,
        );
        await tester.tap(_key('warehouse-product-name-$id'));
        await tester.pumpAndSettle();
        expect(find.byType(InventoryStockProductDetails), findsNothing);
        expect(_key('warehouse-product-details-close'), findsNothing);
        expect(_key('warehouse-product-menu-$id'), findsNothing);
        expect(_key('warehouse-product-purchases-sheet'), findsOneWidget);
        await tester.tap(_key('warehouse-product-purchases-close'));
        await tester.pumpAndSettle();
      }
      await _showProduct(tester, 'liquid');
      final total = _key('warehouse-category-total-Chemicals');
      final totalText = tester.widget<Text>(total).data!;
      expect(totalText, '₹1,760');
      expect(totalText, isNot(contains('kg')));
      expect(totalText, isNot(contains(' L')));
      for (final id in ['liquid', 'powder']) {
        final row = _key('warehouse-product-$id');
        expect(
          find.descendant(
            of: row,
            matching: find.textContaining(RegExp(r'\bavailable\b')),
          ),
          findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'store value includes every active category and stays stable across searches',
    (tester) async {
      await _pumpStock(
        tester,
        stock: [
          _product('alpha', 'feed alpha', 'Feed', 10, value: 150.25),
          _product('beta', 'feed beta', 'Feed', 5, value: 300.5),
          _product(
            'liquid',
            'pond cleanser',
            'Chemicals',
            20,
            unit: 'L',
            value: 299.25,
          ),
          _product('zero', 'feed empty', 'Feed', 0, value: 0),
          _product(
            'archived',
            'old feed',
            'Feed',
            0,
            value: 9999,
            archived: true,
          ),
          _product('unsupported', 'equipment', 'Equipment', 1, value: 9999),
        ],
      );
      void expectStoreValue() => expect(
        tester.widget<Text>(_key('warehouse-store-value')).data,
        '₹750',
      );
      expectStoreValue();
      expect(
        tester.widget<Text>(_key('warehouse-category-total-Feed')).data,
        '₹451',
      );
      expect(_key('warehouse-product-zero'), findsNothing);
      expect(_key('warehouse-product-archived'), findsNothing);
      expect(_key('warehouse-product-unsupported'), findsNothing);

      await tester.enterText(_key('inventory-search'), 'alpha');
      await tester.pumpAndSettle();
      expectStoreValue();
      expect(_key('warehouse-product-alpha'), findsOneWidget);
      expect(_key('warehouse-product-beta'), findsNothing);
      expect(
        tester.widget<Text>(_key('warehouse-category-total-Feed')).data,
        '₹150',
      );

      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      expectStoreValue();
      expect(_key('warehouse-back-to-stock'), findsNothing);
      expect(_key('warehouse-product-alpha'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unpriced positive stock does not appear to have zero value', (
    tester,
  ) async {
    await _pumpStock(
      tester,
      stock: [_product('unpriced', 'feed without a saved price', 'Feed', 10)],
    );
    expect(tester.widget<Text>(_key('warehouse-store-value')).data, '—');
    expect(
      tester.widget<Text>(_key('warehouse-category-total-Feed')).data,
      '—',
    );
    expect(_key('warehouse-product-unpriced'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'partial prices disclose missing values and retain recorded zero cost',
    (tester) async {
      await _pumpStock(
        tester,
        stock: [
          _product('priced', 'feed with price', 'Feed', 10, value: 25.5),
          _product('unpriced', 'feed without price', 'Feed', 5),
          _product('free', 'feed with recorded zero cost', 'Feed', 2, value: 0),
          _product('empty', 'exhausted feed without price', 'Feed', 0),
        ],
      );
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹26');
      expect(
        tester.widget<Text>(_key('warehouse-category-total-Feed')).data,
        '₹26',
      );
      expect(
        find.text('Known value · Prices unavailable for 1 product.'),
        findsOneWidget,
      );
      expect(find.textContaining('products · Known value'), findsOneWidget);
      await tester.enterText(_key('inventory-search'), 'recorded zero');
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('warehouse-category-total-Feed')).data,
        '₹0',
      );
      expect(tester.widget<Text>(_key('warehouse-store-value')).data, '₹26');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'category links and Add a Store Record preserve navigation without a history link',
    (tester) async {
      await _pumpStock(tester, initialCategory: 'Probiotics');
      expect(
        tester
            .widget<InventoryStockView>(find.byType(InventoryStockView))
            .category,
        'Probiotics',
      );
      expect(_key('warehouse-category-section-Probiotics'), findsOneWidget);
      expect(_key('warehouse-category-section-Feed'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Add Probiotics'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InventoryManageItemScreen>(
              find.byType(InventoryManageItemScreen),
            )
            .initialCategory,
        'Probiotics',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(_key('warehouse-stock-history'), findsNothing);
      expect(find.text('Purchase history'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (width, scale, bold) in [
    (320.0, 1.5, false),
    (390.0, 2.0, true),
  ]) {
    testWidgets(
      'tables and store value stay usable at $width / $scale / bold $bold',
      (tester) async {
        final longProduct = _product(
          'long',
          'a very long pond mineral and nutritional supplement blend',
          'Other',
          1234567.125,
          weight: .5,
          pack: 'packets',
          value: 12345678.25,
        );
        await _pumpStock(
          tester,
          width: width,
          scale: scale,
          boldText: bold,
          stock: [..._previewStock, longProduct],
        );
        expect(_key('warehouse-category-filter'), findsNothing);
        expect(_key('warehouse-store-value'), findsOneWidget);
        await tester.enterText(_key('inventory-search'), 'Supplements');
        await tester.pumpAndSettle();
        expect(_key('warehouse-product-vitamin'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(_key('inventory-search-clear'));
        await tester.pumpAndSettle();
        for (final item in [..._previewStock, longProduct]) {
          await _showProduct(tester, item.id);
          expect(
            _key('warehouse-product-name-${item.id}').hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
        await tester.tap(_key('warehouse-product-name-long'));
        await tester.pumpAndSettle();
        expect(find.byType(InventoryStockProductDetails), findsNothing);
        expect(tester.takeException(), isNull);
        expect(_key('warehouse-product-purchases-sheet'), findsOneWidget);
        await tester.tap(_key('warehouse-product-purchases-close'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilledButton, 'Add a Store Record').hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  if (Platform.environment['BLUETRACE_CAPTURE_WAREHOUSE_TABLES'] == '1') {
    testWidgets('capture implemented clean stock tables for review', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans');
        for (final path in [
          '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
          '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
        ]) {
          font.addFont(
            Future.value(ByteData.sublistView(await File(path).readAsBytes())),
          );
        }
        await font.load();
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
      Future<void> capture(String name, GlobalKey key) async {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('../../preview/store-value-implemented')
            ..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      final boundary = GlobalKey();
      await _pumpStock(tester, boundary: boundary);
      await capture('warehouse-stock', boundary);
      expect(_key('warehouse-category-filter'), findsNothing);
      await _showProduct(tester, 'other');
      await capture('lower-categories', boundary);
      await tester.enterText(_key('inventory-search'), 'Feed');
      await tester.pumpAndSettle();
      await capture('feed-category-value', boundary);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final largeBoundary = GlobalKey();
      await _pumpStock(tester, scale: 2, boundary: largeBoundary);
      await capture('large-text', largeBoundary);
      expect(_key('warehouse-category-filter'), findsNothing);
      expect(_key('warehouse-show-out-of-stock').hitTestable(), findsOneWidget);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      await capture('large-text-out-of-stock', largeBoundary);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
