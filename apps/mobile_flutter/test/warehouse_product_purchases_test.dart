import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _farm = FarmChoice('farm', 'Blue Farm');
Finder _key(String value) => find.byKey(ValueKey(value));

Map<String, dynamic> _product(
  String id, {
  double remaining = 75,
  double? value = 5250,
  bool archived = false,
  double weight = 25,
}) => {
  'id': id,
  'farm_id': _farm.id,
  'name': 'Avanti · Feed 2',
  'category': 'Feed',
  'brand': 'Avanti',
  'feed_code': '2',
  'unit': 'kg',
  'package_weight': weight,
  'package_unit': 'bags',
  'remaining': remaining,
  'total': 100.0,
  'remaining_value': value,
  if (archived) 'archived_at': '2026-11-01T10:00:00Z',
};

StoreStockAddition _purchase(
  String id, {
  String? productId = 'feed25',
  String? date = '2026-11-01',
  double quantity = 50,
  double? total = 3500,
  double? inputQuantity = 2,
  String? inputUnit = 'bags',
  String? receivedAt = '2026-11-01T10:00:00Z',
  int? fifo,
}) => StoreStockAddition({
  'id': id,
  'product_id': ?productId,
  'name': 'Avanti · Feed 2',
  'category': 'Feed',
  'brand': 'Avanti',
  'feed_code': '2',
  'quantity': quantity,
  'unit': 'kg',
  'purchase_quantity': ?inputQuantity,
  'purchase_unit': ?inputUnit,
  'package_weight': 25.0,
  'package_unit': 'bags',
  'record_date': ?date,
  'received_at': ?receivedAt,
  'fifo_sequence': ?fifo,
  'total_cost': ?total,
  'previous_quantity': 0.0,
  'quantity_after': quantity,
  'actor_name': 'Kumar',
});

StoreEditEntry _entry(
  StoreStockAddition row, {
  double? remaining,
  String? createdAt,
  String kind = 'purchase',
}) => StoreEditEntry({
  ...row.data,
  'kind': kind,
  'remaining': ?remaining,
  'created_at': createdAt ?? row.addedAt?.toIso8601String(),
  'can_edit': false,
  'can_edit_product': false,
  'can_edit_price': false,
});

class _WarehouseRepository extends InventoryRepository {
  _WarehouseRepository({
    List<Map<String, dynamic>>? products,
    List<StoreStockAddition>? purchases,
    List<StoreEditEntry>? entries,
  }) : products = products ?? [_product('feed25')],
       purchases = purchases ?? [_purchase('first')],
       entries =
           entries ??
           [
             for (final row in purchases ?? [_purchase('first')])
               _entry(row, remaining: row.quantity),
           ],
       super(demo: true);
  final List<Map<String, dynamic>> products;
  final List<StoreStockAddition> purchases;
  final List<StoreEditEntry> entries;
  int historyFailures = 0, historyCalls = 0;
  int remainingFailures = 0, remainingCalls = 0;
  Completer<List<StoreStockAddition>>? pendingHistory;
  Completer<List<StoreEditEntry>>? pendingRemaining;
  final archiveChanges = <bool>[];

  @override
  Future<List<InventoryItem>> stock(String farm) async => [
    for (final product in products) InventoryItem(product),
  ];

  @override
  Future<List<StoreStockAddition>> stockHistory(String farm) async {
    historyCalls++;
    if (historyFailures-- > 0) throw const FormatException('Try again');
    return pendingHistory?.future ?? purchases;
  }

  Future<List<StoreEditEntry>> remainingHistory() async {
    remainingCalls++;
    if (remainingFailures-- > 0) throw const FormatException('Try again');
    return pendingRemaining?.future ?? entries;
  }

  @override
  Future<void> setProductArchived({
    required String farmId,
    required String productId,
    required bool archived,
  }) async {
    archiveChanges.add(archived);
    products.singleWhere((row) => row['id'] == productId)['archived_at'] =
        archived ? '2026-11-01T10:00:00Z' : null;
  }
}

Future<void> _pump(
  WidgetTester tester,
  InventoryRepository repository, {
  StoreAccess access = const StoreAccess(canAdd: true, canRemove: true),
  double width = 390,
  double scale = 1,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        inventoryRepositoryProvider.overrideWithValue(repository),
        storeAccessProvider(_farm.id).overrideWith((ref) async => access),
        if (repository is _WarehouseRepository)
          storeEditHistoryProvider(
            _farm.id,
          ).overrideWith((ref) => repository.remainingHistory()),
        storePlRepositoryProvider.overrideWithValue(
          StorePlRepository(demo: true, inventory: repository),
        ),
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        applicationCatalogProvider.overrideWith((ref) async => []),
        localTreatmentProductsProvider.overrideWith((ref) async => []),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const InventoryWarehouseScreen(farm: _farm),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  String product, {
  bool settle = true,
}) async {
  final row = _key('warehouse-product-$product');
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(_key('warehouse-product-name-$product'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
  expect(_key('warehouse-product-purchases-sheet'), findsOneWidget);
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    160,
    scrollable: find.descendant(
      of: _key('warehouse-product-purchases-scroll'),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'purchase actions preserve every pixel of the warehouse stock list',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      final search = TextEditingController();
      addTearDown(search.dispose);
      final stock = [
        InventoryItem(_product('feed25')),
        InventoryItem(_product('depleted', remaining: 0, value: 0)),
      ];
      Future<List<int>> render({required bool purchases}) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AquaTheme.light,
              home: Scaffold(
                body: InventoryStockView(
                  items: stock,
                  category: 'All',
                  search: '',
                  searchController: search,
                  onCategoryChanged: (_) {},
                  onSearchChanged: (_) {},
                  onRefresh: () async {},
                  onAdd: () {},
                  showOutOfStock: true,
                  onShowOutOfStockChanged: (_) {},
                  canViewValues: true,
                  onViewProduct: purchases ? (_) {} : null,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return (await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return data!.buffer.asUint8List();
        }))!;
      }

      final original = await render(purchases: false);
      final interactive = await render(purchases: true);
      expect(interactive, orderedEquals(original));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remaining purchases retain separate prices and exact package identity',
    (tester) async {
      final repository = _WarehouseRepository(
        products: [_product('feed25'), _product('feed20', weight: 20)],
        purchases: [
          _purchase('older', date: '2026-10-30'),
          _purchase('newer', total: 3800),
          _purchase('different-package', productId: 'feed20', total: 9000),
          _purchase('unlinked-legacy', productId: null, total: 999),
        ],
        entries: [
          _entry(_purchase('older', date: '2026-10-30'), remaining: 25),
          _entry(_purchase('newer', total: 3800), remaining: 50),
          _entry(
            _purchase('different-package', productId: 'feed20', total: 9000),
            remaining: 50,
          ),
          _entry(
            _purchase('unlinked-legacy', productId: null, total: 999),
            remaining: 50,
          ),
        ],
      );
      await _pump(tester, repository);
      expect(find.text('Store value'), findsOneWidget);
      expect(_key('warehouse-product-purchases-sheet'), findsNothing);
      await _open(tester, 'feed25');
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Product details'), findsNothing);
      expect(
        tester.widget<Text>(_key('warehouse-product-current-stock')).data,
        '75 kg',
      );
      expect(_key('warehouse-product-current-value'), findsNothing);
      expect(find.text('Available Purchases'), findsOneWidget);
      expect(find.text('Remaining purchases'), findsNothing);
      expect(find.text('Oldest stock is used first'), findsNothing);
      expect(
        tester.widget<Text>(_key('warehouse-product-purchase-count')).data,
        '2',
      );
      expect(
        _key('warehouse-product-purchase-different-package'),
        findsNothing,
      );
      expect(_key('warehouse-product-purchase-unlinked-legacy'), findsNothing);
      await _reveal(tester, _key('warehouse-product-purchase-newer'));
      expect(find.text('1 Nov 2026'), findsOneWidget);
      expect(find.textContaining('₹1,900.00'), findsOneWidget);
      expect(find.text('₹3,800.00'), findsNothing);
      await _reveal(tester, _key('warehouse-product-purchase-older'));
      expect(find.text('30 Oct 2026'), findsOneWidget);
      expect(find.textContaining('₹1,750.00'), findsOneWidget);
      expect(find.text('₹3,500.00'), findsNothing);
      expect(find.textContaining('2 bags'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'four historical receipts show only the two batches with remaining stock',
    (tester) async {
      final exhaustedOld = _purchase(
        'exhausted-old',
        date: '2026-10-01',
        receivedAt: '2026-10-01T10:00:00Z',
      );
      final partial = _purchase(
        'partial',
        date: '2026-11-03',
        receivedAt: '2026-11-01T10:00:00Z',
      );
      final full = _purchase(
        'full',
        date: '2026-11-01',
        receivedAt: '2026-11-02T10:00:00Z',
        total: 3800,
      );
      final exhaustedNew = _purchase(
        'exhausted-new',
        receivedAt: '2026-11-03T10:00:00Z',
      );
      final repository = _WarehouseRepository(
        purchases: [exhaustedOld, partial, full, exhaustedNew],
        entries: [
          _entry(exhaustedOld, remaining: 0),
          _entry(partial, remaining: 25),
          _entry(full, remaining: 50),
          _entry(exhaustedNew, remaining: 0),
        ],
      );
      await _pump(tester, repository);
      await _open(tester, 'feed25');
      expect(
        tester.widget<Text>(_key('warehouse-product-purchase-count')).data,
        '2',
      );
      expect(_key('warehouse-product-purchase-exhausted-old'), findsNothing);
      expect(_key('warehouse-product-purchase-exhausted-new'), findsNothing);
      expect(
        tester.widget<Text>(_key('warehouse-purchase-remaining-partial')).data,
        contains('25 kg'),
      );
      expect(
        tester.widget<Text>(_key('warehouse-purchase-remaining-full')).data,
        contains('50 kg'),
      );
      expect(
        find.descendant(
          of: _key('warehouse-product-purchase-partial'),
          matching: find.textContaining('2 bags'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(_key('warehouse-product-purchase-partial')).dy,
        lessThan(tester.getTopLeft(_key('warehouse-product-purchase-full')).dy),
      );
      expect(await repository.stockHistory(_farm.id), hasLength(4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('exhausted purchases leave a truthful empty remaining list', (
    tester,
  ) async {
    final first = _purchase('first');
    final second = _purchase('second');
    await _pump(
      tester,
      _WarehouseRepository(
        products: [_product('feed25', remaining: 0, value: 0)],
        purchases: [first, second],
        entries: [_entry(first, remaining: 0), _entry(second, remaining: 0)],
      ),
    );
    await tester.tap(_key('warehouse-show-out-of-stock'));
    await tester.pumpAndSettle();
    await _open(tester, 'feed25');
    expect(_key('warehouse-product-purchase-first'), findsNothing);
    expect(_key('warehouse-product-purchase-second'), findsNothing);
    expect(
      tester.widget<Text>(_key('warehouse-product-purchase-count')).data,
      '0',
    );
    await _reveal(tester, _key('warehouse-product-purchases-empty'));
    expect(_key('warehouse-product-purchases-empty'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remaining list uses received time then FIFO sequence', (
    tester,
  ) async {
    final fallback = _purchase(
      'fallback',
      receivedAt: null,
      date: '2026-11-05',
    );
    final firstSequence = _purchase('z-first-sequence', fifo: 1);
    final secondSequence = _purchase('a-second-sequence', fifo: 2);
    await _pump(
      tester,
      _WarehouseRepository(
        purchases: [secondSequence, firstSequence, fallback],
        entries: [
          _entry(secondSequence, remaining: 25),
          _entry(firstSequence, remaining: 25),
          _entry(fallback, remaining: 25, createdAt: '2026-10-29T10:00:00Z'),
        ],
      ),
    );
    await _open(tester, 'feed25');
    Future<double> contentPosition(String id) async {
      final card = _key('warehouse-product-purchase-$id');
      await _reveal(tester, card);
      final scroll = tester.state<ScrollableState>(
        find.descendant(
          of: _key('warehouse-product-purchases-scroll'),
          matching: find.byType(Scrollable),
        ),
      );
      return tester.getTopLeft(card).dy + scroll.position.pixels;
    }

    final fallbackPosition = await contentPosition('fallback');
    final firstPosition = await contentPosition('z-first-sequence');
    final secondPosition = await contentPosition('a-second-sequence');
    expect(fallbackPosition, lessThan(firstPosition));
    expect(firstPosition, lessThan(secondPosition));
    expect(tester.takeException(), isNull);
  });

  testWidgets('remaining popup matches the Purchase History detail height', (
    tester,
  ) async {
    await _pump(tester, _WarehouseRepository());
    await _open(tester, 'feed25');
    final productHeight = tester
        .getSize(_key('warehouse-product-purchases-sheet'))
        .height;
    final productBox = tester.widget<FractionallySizedBox>(
      find
          .ancestor(
            of: _key('warehouse-product-purchases-sheet'),
            matching: find.byType(FractionallySizedBox),
          )
          .first,
    );
    expect(productBox.heightFactor, .62);
    await _reveal(tester, _key('warehouse-view-purchase-first'));
    await tester.tap(_key('warehouse-view-purchase-first'));
    await tester.pumpAndSettle();
    final detail = tester.widget<FractionallySizedBox>(
      _key('purchase-detail-sheet'),
    );
    expect(detail.heightFactor, .62);
    expect(
      tester.getSize(_key('purchase-detail-sheet')).height,
      closeTo(productHeight, .01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'read-only products hide all prices including original purchase details',
    (tester) async {
      await _pump(
        tester,
        _WarehouseRepository(),
        access: const StoreAccess(canAdd: false, canRemove: false),
      );
      await _open(tester, 'feed25');
      expect(_key('warehouse-product-current-value'), findsNothing);
      expect(
        find.descendant(
          of: _key('warehouse-product-purchases-sheet'),
          matching: find.textContaining('₹'),
        ),
        findsNothing,
      );
      expect(
        find.text('Purchase prices are visible to the farm owner.'),
        findsOneWidget,
      );
      await _reveal(tester, _key('warehouse-view-purchase-first'));
      expect(find.text('Price per bag'), findsNothing);
      expect(find.text('₹3,500.00'), findsNothing);
      expect(find.text('₹1,750.00'), findsNothing);
      await tester.tap(_key('warehouse-view-purchase-first'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-purchases-sheet'), findsNothing);
      expect(_key('purchase-detail-sheet'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('purchase-detail-sheet'),
          matching: find.textContaining('₹'),
        ),
        findsNothing,
      );
      expect(find.text('₹3,500.00'), findsNothing);
      expect(find.text('₹1,750.00'), findsNothing);
      expect(_key('purchase-detail-edit'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'legacy purchases show stock units and unknown amounts without guessing',
    (tester) async {
      await _pump(
        tester,
        _WarehouseRepository(
          products: [_product('feed25', value: null)],
          purchases: [
            _purchase(
              'legacy',
              date: null,
              total: null,
              inputQuantity: null,
              inputUnit: null,
              receivedAt: null,
            ),
          ],
        ),
      );
      await _open(tester, 'feed25');
      expect(_key('warehouse-product-current-value'), findsNothing);
      await _reveal(tester, _key('warehouse-product-purchase-legacy'));
      expect(find.text('Date not recorded'), findsOneWidget);
      expect(
        tester.widget<Text>(_key('warehouse-purchase-remaining-legacy')).data,
        contains('50 kg'),
      );
      expect(find.textContaining('kg'), findsWidgets);
      expect(
        find.descendant(
          of: _key('warehouse-product-purchases-sheet'),
          matching: find.text('₹0.00'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history error can retry and current stock updates while sheet is open',
    (tester) async {
      final repository = _WarehouseRepository()..historyFailures = 1;
      await _pump(tester, repository);
      await _open(tester, 'feed25');
      expect(find.text('Purchases could not be loaded.'), findsOneWidget);
      await _reveal(tester, find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.historyCalls, 2);
      expect(find.text('Purchases could not be loaded.'), findsNothing);
      repository.products.single['remaining'] = 50.0;
      repository.products.single['remaining_value'] = 3500.0;
      repository.entries.single.data['remaining'] = 50.0;
      final scope = ProviderScope.containerOf(
        tester.element(_key('warehouse-product-purchases-sheet')),
      );
      scope.invalidate(inventoryStockProvider(_farm.id));
      scope.invalidate(storeEditHistoryProvider(_farm.id));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('warehouse-product-current-stock')).data,
        '50 kg',
      );
      expect(_key('warehouse-product-current-value'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remaining balances load before any receipt is called available',
    (tester) async {
      final pending = Completer<List<StoreEditEntry>>();
      final repository = _WarehouseRepository()..pendingRemaining = pending;
      await _pump(tester, repository);
      await _open(tester, 'feed25', settle: false);
      expect(_key('warehouse-product-purchase-first'), findsNothing);
      expect(
        find.descendant(
          of: _key('warehouse-product-purchases-sheet'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      pending.complete(repository.entries);
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-purchase-first'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('remaining balance failures can retry independently', (
    tester,
  ) async {
    final repository = _WarehouseRepository()..remainingFailures = 1;
    await _pump(tester, repository);
    await _open(tester, 'feed25');
    expect(_key('warehouse-product-purchase-first'), findsNothing);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    await _reveal(tester, find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.remainingCalls, 2);
    expect(_key('warehouse-product-purchase-first'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown or mismatched remaining balances are never guessed', (
    tester,
  ) async {
    final unknown = _purchase('unknown');
    final mismatched = _purchase('mismatched');
    final removal = _purchase('removal');
    await _pump(
      tester,
      _WarehouseRepository(
        purchases: [unknown, mismatched, removal],
        entries: [
          _entry(unknown),
          _entry(
            _purchase('mismatched', productId: 'another-package'),
            remaining: 50,
          ),
          _entry(removal, remaining: 50, kind: 'removal'),
        ],
      ),
    );
    await _open(tester, 'feed25');
    expect(_key('warehouse-product-purchase-unknown'), findsNothing);
    expect(_key('warehouse-product-purchase-mismatched'), findsNothing);
    expect(_key('warehouse-product-purchase-removal'), findsNothing);
    await _reveal(tester, find.text('Retry'));
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reopening refreshes both receipt history and remaining batches',
    (tester) async {
      final repository = _WarehouseRepository();
      await _pump(tester, repository);
      await _open(tester, 'feed25');
      expect(_key('warehouse-product-purchase-first'), findsOneWidget);
      final historyCalls = repository.historyCalls;
      final remainingCalls = repository.remainingCalls;
      await tester.tap(_key('warehouse-product-purchases-close'));
      await tester.pumpAndSettle();

      final second = _purchase('second', quantity: 25, inputQuantity: 1);
      repository.purchases.add(second);
      repository.entries.single.data['remaining'] = 0.0;
      repository.entries.add(_entry(second, remaining: 25));
      await _open(tester, 'feed25');
      expect(repository.historyCalls, greaterThan(historyCalls));
      expect(repository.remainingCalls, greaterThan(remainingCalls));
      expect(_key('warehouse-product-purchase-first'), findsNothing);
      expect(_key('warehouse-product-purchase-second'), findsOneWidget);
      expect(
        tester.widget<Text>(_key('warehouse-purchase-remaining-second')).data,
        contains('25 kg'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pull refresh reloads remaining quantities alongside receipts', (
    tester,
  ) async {
    final repository = _WarehouseRepository();
    await _pump(tester, repository);
    await _open(tester, 'feed25');
    final historyCalls = repository.historyCalls;
    final remainingCalls = repository.remainingCalls;
    repository.entries.single.data['remaining'] = 25.0;
    final refresh = tester.widget<RefreshIndicator>(
      find.descendant(
        of: _key('warehouse-product-purchases-sheet'),
        matching: find.byType(RefreshIndicator),
      ),
    );
    final refreshed = refresh.onRefresh();
    await tester.pumpAndSettle();
    await refreshed;
    expect(repository.historyCalls, greaterThan(historyCalls));
    expect(repository.remainingCalls, greaterThan(remainingCalls));
    expect(
      tester.widget<Text>(_key('warehouse-purchase-remaining-first')).data,
      contains('25 kg'),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'confirmed remaining batches keep availability consistent across request snapshots',
    (tester) async {
      for (final (stockBalance, receiptBalance) in [(0.0, 50.0), (50.0, 0.0)]) {
        await _pump(
          tester,
          _WarehouseRepository(
            products: [_product('feed25', remaining: stockBalance)],
            entries: [_entry(_purchase('first'), remaining: receiptBalance)],
          ),
        );
        if (stockBalance == 0) {
          await tester.tap(_key('warehouse-show-out-of-stock'));
          await tester.pumpAndSettle();
        }
        await _open(tester, 'feed25');
        expect(
          tester.widget<Text>(_key('warehouse-product-current-stock')).data,
          '${inventoryNumber(receiptBalance)} kg',
        );
        expect(_key('warehouse-archive-feed25'), findsNothing);
        if (receiptBalance > 0) {
          expect(_key('warehouse-product-purchase-first'), findsOneWidget);
          expect(
            tester
                .widget<Text>(_key('warehouse-purchase-remaining-first'))
                .data,
            contains('50 kg'),
          );
        } else {
          expect(_key('warehouse-product-purchase-first'), findsNothing);
          await _reveal(tester, _key('warehouse-product-purchases-empty'));
        }
        await tester.tap(_key('warehouse-product-purchases-close'));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'depleted products open purchase history without archive or restore actions',
    (tester) async {
      final repository = _WarehouseRepository(
        products: [_product('feed25', remaining: 0, value: 0)],
        entries: [_entry(_purchase('first'), remaining: 0)],
      );
      await _pump(tester, repository);
      expect(_key('warehouse-product-feed25'), findsNothing);
      await tester.tap(_key('warehouse-show-out-of-stock'));
      await tester.pumpAndSettle();
      await _open(tester, 'feed25');
      expect(_key('warehouse-archive-feed25'), findsNothing);
      expect(_key('warehouse-restore-feed25'), findsNothing);
      expect(_key('warehouse-product-purchases-sheet'), findsOneWidget);
      expect(repository.archiveChanges, isEmpty);
      await tester.tap(_key('warehouse-product-purchases-close'));
      await tester.pumpAndSettle();
      expect(_key('warehouse-product-feed25'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('small phone and large text retain purchase and close actions', (
    tester,
  ) async {
    await _pump(tester, _WarehouseRepository(), width: 320, scale: 1.5);
    await _open(tester, 'feed25');
    await _reveal(tester, _key('warehouse-view-purchase-first'));
    await tester.tap(_key('warehouse-view-purchase-first'));
    await tester.pumpAndSettle();
    expect(_key('purchase-detail-sheet'), findsOneWidget);
    await tester.tap(_key('purchase-detail-close'));
    await tester.pumpAndSettle();
    expect(find.byType(InventoryWarehouseScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'selected receipt opens original edit form and refreshes warehouse balance',
    (tester) async {
      final repository = InventoryRepository(demo: true);
      Future<void> add(String id, double bags, double bagPrice) =>
          repository.purchase(
            InventoryPurchase(
              farmId: _farm.id,
              category: 'Feed',
              name: 'Avanti',
              brand: 'Avanti',
              feedCode: '2',
              quantity: bags,
              unit: 'bags',
              packageWeight: 25,
              packageUnit: 'bags',
              price: bagPrice,
              recordDate: storePlToday(),
            ),
            id,
          );
      await add('first', 2, 1750);
      await add('second', 1, 1900);
      final product = (await repository.stock(_farm.id)).single;
      await _pump(tester, repository);
      await _open(tester, product.id);
      await _reveal(tester, _key('warehouse-view-purchase-first'));
      await tester.tap(_key('warehouse-view-purchase-first'));
      await tester.pumpAndSettle();
      await tester.tap(_key('purchase-detail-edit'));
      await tester.pumpAndSettle();
      expect(find.byType(InventoryManageItemScreen), findsOneWidget);
      final quantity = _key('inventory-quantity');
      await tester.ensureVisible(quantity);
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(quantity).controller!.text, '2');
      await tester.enterText(quantity, '3');
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(_key('save-purchase-edit'));
      await tester.pumpAndSettle();
      expect(find.byType(InventoryWarehouseScreen), findsOneWidget);
      expect((await repository.stock(_farm.id)).single.remaining, 100);
      final receipts = await repository.stockHistory(_farm.id);
      expect(receipts.singleWhere((row) => row.id == 'first').quantity, 75);
      expect(
        receipts.singleWhere((row) => row.id == 'second').totalPrice,
        1900,
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await _open(tester, product.id);
      expect(
        tester.widget<Text>(_key('warehouse-product-current-stock')).data,
        '100 kg',
      );
      expect(tester.takeException(), isNull);
    },
  );

  if (Platform.environment['BLUETRACE_CAPTURE_PRODUCT_PURCHASES'] == '1') {
    testWidgets('capture current warehouse and product purchase popup', (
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
      final boundary = GlobalKey();
      final exhaustedFirst = _purchase(
        'exhausted-first',
        date: '2026-10-25',
        receivedAt: '2026-10-25T10:00:00Z',
        quantity: 500,
        inputQuantity: 20,
        total: 29000,
      );
      final exhaustedSecond = _purchase(
        'exhausted-second',
        date: '2026-10-28',
        receivedAt: '2026-10-28T10:00:00Z',
        quantity: 250,
        inputQuantity: 10,
        total: 14500,
      );
      final newer = _purchase(
        'newer',
        date: '2026-11-03',
        receivedAt: '2026-11-03T10:00:00Z',
        quantity: 500,
        inputQuantity: 20,
        total: 31000,
      );
      final older = _purchase(
        'older',
        date: '2026-11-01',
        receivedAt: '2026-11-01T10:00:00Z',
        quantity: 1500,
        inputQuantity: 60,
        total: 90000,
      );
      await _pump(
        tester,
        _WarehouseRepository(
          products: [_product('feed25', remaining: 1200, value: 73000)],
          purchases: [exhaustedFirst, exhaustedSecond, newer, older],
          entries: [
            _entry(exhaustedFirst, remaining: 0),
            _entry(exhaustedSecond, remaining: 0),
            _entry(newer, remaining: 500),
            _entry(older, remaining: 700),
          ],
        ),
        boundary: boundary,
      );
      Future<void> capture(String name) => tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        final screenshot = await render.toImage(pixelRatio: 2);
        final png = await screenshot.toByteData(format: ui.ImageByteFormat.png);
        final directory = Directory(
          '../../preview/warehouse-remaining-purchases-implemented',
        )..createSync(recursive: true);
        await File(
          '${directory.path}/$name.png',
        ).writeAsBytes(png!.buffer.asUint8List());
        screenshot.dispose();
      });
      await capture('warehouse-first-page');
      await _open(tester, 'feed25');
      await capture('product-purchases');
      await _reveal(tester, _key('warehouse-view-purchase-newer'));
      await tester.tap(_key('warehouse-view-purchase-newer'));
      await tester.pumpAndSettle();
      await capture('purchase-details');
      expect(tester.takeException(), isNull);
    });
  }
}
