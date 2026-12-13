import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/store_stock_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

InventoryPurchase feed(double bags, {double weight = 25}) => InventoryPurchase(
  farmId: 'farm',
  category: 'Feed',
  name: 'Avanti',
  brand: 'Avanti',
  feedNumber: 5,
  quantity: bags,
  unit: 'bags',
  packageWeight: weight,
  packageUnit: 'bags',
  price: 1750,
);
Map<String, dynamic> entry(
  String id, {
  String name = 'Avanti · No. 5',
  String category = 'Feed',
  String actor = 'Ravi',
}) => {
  'id': id,
  'product_id': 'product',
  'name': name,
  'category': category,
  'quantity': 2000,
  'purchase_quantity': 80,
  'purchase_unit': 'bags',
  'total_cost': 140000,
  'unit': 'kg',
  'previous_quantity': 200,
  'quantity_after': 2200,
  'received_at': '2026-09-20T05:00:00Z',
  'actor_name': actor,
  'actor_role': 'MANAGER',
  'package_weight': 25,
  'package_unit': 'bags',
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'restock snapshots use availability after feed usage and survive later usage',
    () async {
      final repo = InventoryRepository(demo: true);
      final date = DateUtils.dateOnly(DateTime.now());
      final pond = QuickPond({
        'id': 'pond',
        'name': 'Pond One',
        'farm_id': 'farm',
        'stocking_date': seedDate(date.subtract(const Duration(days: 10))),
        'purchased_pl': 10000,
        'bonus_pl': 0,
        'status': 'ACTIVE',
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      InventoryPurchase purchase(double kilograms) => InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'Avanti',
        brand: 'Avanti',
        feedCode: '2',
        recordDate: date,
        quantity: kilograms,
        unit: 'kg',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 1750,
      );
      await repo.purchase(purchase(100), 'first');
      final item = (await repo.stock('farm')).single;
      Future<void> consume(double total) => repo.saveFeed(
        pond: pond,
        date: date,
        productId: item.feedProductId,
        inventoryProductId: item.id,
        sessions: const [null, null, null, null],
        total: total,
        feedingTime: '08:00',
        notes: '',
      );

      await consume(80);
      expect((await repo.stock('farm')).single.remaining, 20);
      await repo.purchase(purchase(50), 'restock');
      final history = await repo.stockHistory('farm');
      final first = history.firstWhere((row) => row.id == 'first');
      final restock = history.firstWhere((row) => row.id == 'restock');
      expect(first.previousQuantity, 0);
      expect(first.quantityAfter, 100);
      expect(restock.previousQuantity, 20);
      expect(restock.quantity, 50);
      expect(restock.quantityAfter, 70);
      expect((await repo.stock('farm')).single.purchasedTotal, 150);

      await consume(90);
      await repo.purchase(purchase(50), 'restock');
      expect((await repo.stock('farm')).single.remaining, 60);
      final retained = (await repo.stockHistory(
        'farm',
      )).firstWhere((row) => row.id == 'restock');
      expect(retained.previousQuantity, 20);
      expect(retained.quantityAfter, 70);
      expect(await repo.stockHistory('farm'), hasLength(2));
    },
  );
  test(
    'snapshots preserve actor and before/after balances through retries and removals',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(feed(8), 'initial');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.farmer-name.v1', 'Ravi');
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919999999999',
      );
      await prefs.setString('aqualedger.demo.role.919999999999.v1', 'MANAGER');
      await Future.wait([
        repo.purchase(feed(80), 'addition'),
        repo.purchase(feed(80), 'addition'),
      ]);
      final history = await repo.stockHistory('farm');
      expect(history, hasLength(2));
      final row = history.firstWhere((r) => r.id == 'addition');
      expect(row.previousQuantity, 200);
      expect(row.quantity, 2000);
      expect(row.purchaseQuantity, 80);
      expect(row.purchaseUnit, 'bags');
      expect(row.quantityAfter, 2200);
      expect(row.totalPrice, 140000);
      expect(row.actorName, 'Ravi');
      expect(row.actorRole, 'Manager');
      expect(row.addedAt, isNotNull);
      await prefs.setString('aqualedger.demo.farmer-name.v1', 'New name');
      await prefs.setString('aqualedger.demo.role.919999999999.v1', 'FARMER');
      final stock = (await repo.stock('farm')).single;
      await repo.removeStock(
        farmId: 'farm',
        productId: stock.id,
        quantity: 100,
        unit: 'kg',
        request: 'remove',
      );
      final saved = (await repo.stockHistory(
        'farm',
      )).firstWhere((r) => r.id == 'addition');
      expect(saved.actorName, 'Ravi');
      expect(saved.quantityAfter, 2200);
      expect((await repo.stock('farm')).single.remaining, 2100);
      expect(await repo.stockHistory('another-farm'), isEmpty);
    },
  );
  test(
    'previous stock includes earlier purchases of the same product',
    () async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(feed(8), 'first');
      await repo.purchase(feed(8), 'second');
      final row = (await repo.stockHistory(
        'farm',
      )).firstWhere((r) => r.id == 'second');
      expect(row.previousQuantity, 200);
      expect(row.quantityAfter, 400);
    },
  );
  test('legacy receipts do not invent balances, dates, or author', () async {
    SharedPreferences.setMockInitialValues({
      InventoryRepository.demoKey: jsonEncode({
        'products': [
          {
            'id': 'p',
            'farm_id': 'farm',
            'name': 'Legacy',
            'category': 'Feed',
            'unit': 'kg',
          },
        ],
        'receipts': [
          {'id': 'r', 'product_id': 'p', 'quantity': 100, 'remaining': 20},
        ],
        'usage': [],
      }),
    });
    final row = (await InventoryRepository(
      demo: true,
    ).stockHistory('farm')).single;
    expect(row.quantity, 100);
    expect(row.previousQuantity, isNull);
    expect(row.quantityAfter, isNull);
    expect(row.addedAt, isNull);
    expect(row.actorName, 'Name not recorded');
    expect(row.totalPrice, isNull);
    expect(row.purchaseDate, isNull);
  });
  test(
    'live history retrieves every page and preserves farm scoping',
    () async {
      final offsets = <int>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final body = jsonDecode(request.body) as Map;
          expect(request.url.path, '/rest/v1/rpc/get_store_stock_history');
          expect(body['p_farm'], 'farm');
          final offset = body['p_offset'] as int;
          offsets.add(offset);
          return http.Response(
            jsonEncode(
              offset < 200
                  ? [for (var i = 0; i < 100; i++) entry('$offset-$i')]
                  : [],
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      expect(
        await InventoryRepository(
          demo: false,
          client: client,
        ).stockHistory('farm'),
        hasLength(200),
      );
      expect(offsets, [0, 100, 200]);
    },
  );
  test(
    'history does not duplicate a receipt shifted across a page boundary',
    () async {
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final offset = (jsonDecode(request.body) as Map)['p_offset'] as int;
          return http.Response(
            jsonEncode(
              offset == 0
                  ? [for (var i = 0; i < 100; i++) entry('$i')]
                  : [entry('99'), entry('100')],
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final rows = await InventoryRepository(
        demo: false,
        client: client,
      ).stockHistory('farm');
      expect(rows, hasLength(101));
      expect(rows.map((r) => r.id).toSet(), hasLength(101));
    },
  );
  test(
    'purchase dates prefer chosen dates and use a farm day for legacy receipts',
    () {
      final chosen = StoreStockAddition({
        ...entry('chosen'),
        'record_date': '2026-09-10',
        'purchase_date': '2026-09-20',
      });
      expect(chosen.purchaseDate, DateTime(2026, 9, 10));
      final farmDay = StoreStockAddition({
        ...entry('farm-day'),
        'purchase_date': '2026-09-21',
      });
      expect(farmDay.purchaseDate, DateTime(2026, 9, 21));
      final midnight = StoreStockAddition({
        ...entry('midnight'),
        'received_at': '2026-09-20T23:30:00Z',
      });
      expect(midnight.purchaseDate, DateTime(2026, 9, 21));
      expect(
        StoreStockAddition({...entry('free'), 'total_cost': 0}).totalPrice,
        0,
      );
    },
  );
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('history is readable at width $width and text scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              storePlPurchaseHistoryProvider(
                'farm',
              ).overrideWith((ref) async => []),
              storeStockHistoryProvider('farm').overrideWith(
                (ref) async => [
                  StoreStockAddition(entry('one')),
                  StoreStockAddition(
                    entry(
                      'two',
                      name: 'Mineral mix',
                      category: 'Minerals',
                      actor: 'Kumar',
                    ),
                  ),
                ],
              ),
            ],
            child: MaterialApp(
              theme: AquaTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: const StoreStockHistoryScreen(
                farm: FarmChoice('farm', 'Blue Farm'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Purchase history'), findsOneWidget);
        expect(find.byKey(const ValueKey('purchase-calendar')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('purchase-date-picker')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('purchase-period-customDate')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('purchase-date-dot-2026-09-20')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(
          find.byKey(const ValueKey('purchase-date-2026-09-20')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('purchase-journal-summary')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('purchase-journal-total')),
          findsNothing,
        );
        final vertical = find.descendant(
          of: find.byKey(const ValueKey('purchase-journal-list')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        );
        final firstRow = find.byKey(const ValueKey('purchase-row-one'));
        final secondRow = find.byKey(const ValueKey('purchase-row-two'));
        await tester.scrollUntilVisible(secondRow, 120, scrollable: vertical);
        expect(find.text('Previous stock'), findsNothing);
        expect(
          find.byKey(const ValueKey('purchase-heading-2026-09-20')),
          findsOneWidget,
        );
        for (final row in [firstRow, secondRow]) {
          expect(
            find.descendant(of: row, matching: find.text('2,000 kg')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: row, matching: find.text('₹1,40,000.00')),
            findsOneWidget,
          );
        }
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('purchase-day-total-2026-09-20')),
          120,
          scrollable: vertical,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey('purchase-day-total-2026-09-20')),
              )
              .data,
          '₹2,80,000.00',
        );
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('stock-history-search')),
          'Avanti',
        );
        await tester.pumpAndSettle();
        expect(find.text('Mineral Mix'), findsNothing);
        expect(find.text('Avanthi · No. 5'), findsOneWidget);
        await tester.scrollUntilVisible(firstRow, 120, scrollable: vertical);
        final table = find.byKey(
          const ValueKey('purchase-ledger-table-2026-09-20'),
        );
        final viewport = tester
            .getRect(table)
            .intersect(
              Offset.zero &
                  (tester.view.physicalSize / tester.view.devicePixelRatio),
            );
        final visibleRow = tester.getRect(firstRow).intersect(viewport);
        expect(visibleRow.isEmpty, isFalse);
        await tester.tapAt(visibleRow.center);
        await tester.pumpAndSettle();
        final detail = find.byKey(const ValueKey('purchase-detail-scroll'));
        expect(detail, findsOneWidget);
        expect(
          find.descendant(of: detail, matching: find.text('Avanthi · No. 5')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('purchase-detail-total')),
            matching: find.text('₹1,40,000.00'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detail, matching: find.text('80 bags')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detail, matching: find.text('₹1,750.00')),
          findsOneWidget,
        );
        final detailScrollable = find.descendant(
          of: detail,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('Stock change'),
          180,
          scrollable: detailScrollable,
        );
        for (final balance in ['200 kg', '2,000 kg', '2,200 kg']) {
          expect(
            find.descendant(of: detail, matching: find.text(balance)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: detail, matching: find.text('Ravi')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: detail, matching: find.text('Manager')),
          findsNothing,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('purchase-detail-close'))),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('purchase-detail-close')));
        await tester.pumpAndSettle();
        expect(detail, findsNothing);
        expect(find.text('Mineral Mix'), findsNothing);
        expect(find.text('Avanthi · No. 5'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
