import 'package:aqualedger_mobile/features/farmer/inventory_product_stock_view.dart';
import 'package:aqualedger_mobile/features/farmer/store_monthly_consumption_view.dart';
import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'record_form_test_support.dart'
    show
        addRecord,
        chooseRecordProduct,
        recordQuantity,
        recordOptions,
        saveRecordForm;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_feed_form.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'store_record_tabs_test.dart' show chooseStoreCategory;

void main() {
  late InventoryRepository repo;
  late QuickPond pond;
  final today = DateUtils.dateOnly(DateTime.now());
  setUp(() {
    repo = InventoryRepository(demo: true);
    pond = QuickPond({
      'id': 'pond',
      'name': 'Pond One',
      'farm_id': 'farm',
      'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
      'purchased_pl': 10000,
      'bonus_pl': 0,
      'status': 'ACTIVE',
      'check_tray_count': 3,
    });
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
  });
  InventoryPurchase feed(double qty, double price, {DateTime? recordDate}) =>
      InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'Avanti',
        brand: 'Avanti',
        feedNumber: 2,
        quantity: qty,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: price,
        recordDate: recordDate,
      );
  Future<void> saveFeed(
    InventoryItem item,
    double qty, {
    List<double?> sessions = const [null, null, null, null],
  }) => repo.saveFeed(
    pond: pond,
    date: today,
    productId: item.feedProductId,
    inventoryProductId: item.id,
    sessions: sessions,
    total: qty,
    feedingTime: '08:00',
    notes: '',
  );
  Future<void> remove(
    InventoryItem item,
    double amount,
    String request, {
    String unit = 'bags',
  }) => repo.removeStock(
    farmId: 'farm',
    productId: item.id,
    quantity: amount,
    unit: unit,
    request: request,
  );
  test(
    'remove stock converts bags, rejects oversell and duplicate changes, preserves purchases and costs',
    () async {
      await repo.purchase(feed(4, 1000), 'purchase');
      var item = (await repo.stock('farm')).single;
      await saveFeed(item, 50);
      await expectLater(
        remove(item, 10, 'large'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Only 50 kg · 2 bags'),
          ),
        ),
      );
      expect((await repo.stock('farm')).single.remaining, 50);
      await remove(item, 1, 'remove');
      await remove(item, 1, 'remove');
      await expectLater(remove(item, 2, 'remove'), throwsFormatException);
      item = (await repo.stock('farm')).single;
      expect(item.total, 100);
      expect(item.remaining, 25);
      expect((await repo.pondUsage('farm')).single['total_cost'], 2000);
      // Returning a pond allocation restores only the pond's own stock.
      await saveFeed(item, 25);
      expect((await repo.stock('farm')).single.remaining, 50);
      await remove(item, 2, 'empty');
      expect((await repo.stock('farm')).single.remaining, 0);
      await expectLater(remove(item, 1, 'none'), throwsFormatException);
    },
  );
  test(
    'concurrent removals and feed cannot oversell, retries deduct once',
    () async {
      await repo.purchase(feed(2, 1000), 'purchase');
      final item = (await repo.stock('farm')).single;
      await Future.wait([remove(item, 1, 'same'), remove(item, 1, 'same')]);
      expect((await repo.stock('farm')).single.remaining, 25);
      final results = await Future.wait([
        remove(item, 1, 'new').then((_) => true).catchError((_) => false),
        saveFeed(item, 25).then((_) => true).catchError((_) => false),
      ]);
      expect(results.where((v) => v).length, 1);
      expect((await repo.stock('farm')).single.remaining, 0);
    },
  );
  test(
    'removal selects exact existing product, farm, unit and precision',
    () async {
      await repo.purchase(feed(2, 1000), 'purchase');
      final item = (await repo.stock('farm')).single;
      for (final q in [0.0, -1.0, double.nan, 0.0001]) {
        await expectLater(remove(item, q, 'bad'), throwsFormatException);
      }
      await expectLater(
        remove(item, 1, 'unit', unit: 'L'),
        throwsFormatException,
      );
      await expectLater(
        repo.removeStock(
          farmId: 'other',
          productId: item.id,
          quantity: 1,
          unit: 'kg',
          request: 'other',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.removeStock(
          farmId: 'farm',
          productId: 'missing',
          quantity: 1,
          unit: 'kg',
          request: 'missing',
        ),
        throwsFormatException,
      );
      expect((await repo.stock('farm')).single.remaining, 50);
    },
  );
  test(
    'packaged and liquid removals use stock units and do not create pond usage',
    () async {
      for (final p in [
        InventoryPurchase(
          farmId: 'farm',
          category: 'Probiotics',
          name: 'Bio',
          quantity: 10,
          unit: 'packets',
          packageWeight: .5,
          packageUnit: 'packets',
          price: 500,
        ),
        InventoryPurchase(
          farmId: 'farm',
          category: 'Chemicals',
          name: 'Liquid',
          quantity: 10,
          unit: 'L',
          price: 700,
        ),
      ]) {
        await repo.purchase(p, p.name);
      }
      final items = await repo.stock('farm');
      await remove(items.first, 3, 'bio-remove', unit: 'packets');
      await remove(items.last, 2, 'liquid-remove', unit: 'L');
      final remaining = await repo.stock('farm');
      expect(remaining.first.remaining, 3.5);
      expect(remaining.last.remaining, 8);
      expect((await repo.pondUsage('farm')).single['total_cost'], 0);
    },
  );
  test(
    'live removal submits selected stock identity and request, no new product fields',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/remove_inventory_stock');
          expect(jsonDecode(request.body), {
            'p_request': 'request',
            'p_farm': 'farm',
            'p_product': 'product',
            'p_quantity': 2.0,
            'p_unit': 'bags',
          });
          calls++;
          return http.Response(
            'null',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      await InventoryRepository(demo: false, client: client).removeStock(
        farmId: 'farm',
        productId: 'product',
        quantity: 2,
        unit: 'bags',
        request: 'request',
      );
      expect(calls, 1);
      await client.dispose();
    },
  );
  test(
    'restock resets Total to remaining plus new stock and never changes old FIFO costs',
    () async {
      final previousDay = today.subtract(const Duration(days: 1));
      await repo.purchase(feed(40, 2400, recordDate: previousDay), 'old96');
      var item = (await repo.stock('farm')).single;
      await saveFeed(item, 950);
      await repo.purchase(feed(40, 2625, recordDate: previousDay), 'new105');
      item = (await repo.stock('farm')).single;
      expect(item.total, 1050);
      expect(item.remaining, 1050);
      expect(item.purchasedTotal, 2000);
      final next = today.subtract(const Duration(days: 1));
      await repo.saveFeed(
        pond: pond,
        date: next,
        productId: item.feedProductId,
        inventoryProductId: item.id,
        sessions: [null, null, null, null],
        total: 100,
        feedingTime: '08:00',
        notes: '',
      );
      final usage = await repo.cropUsage(
        'pond:${seedDate(pond.stockingDate!)}',
      );
      expect(
        usage.firstWhere((r) => r['activity_date'] == seedDate(next))['cost'],
        10050,
      );
      await remove(item, 200, 'return', unit: 'kg');
      final snapshot = await repo.pondUsage('farm');
      expect(snapshot.single['total_cost'], 101250);
      final state =
          jsonDecode(
                (await SharedPreferences.getInstance()).getString(
                  InventoryRepository.demoKey,
                )!,
              )
              as Map;
      expect(state['removals'].single['cost'], 21000);
      await repo.purchase(feed(40, 2625, recordDate: previousDay), 'new105');
      item = (await repo.stock('farm')).single;
      expect(item.total, 1050);
      expect(item.remaining, 750);
    },
  );
  test(
    'Total resets for all product categories including bag variants while purchase ledger survives',
    () async {
      for (final category in inventoryCategories) {
        final p = category == 'Feed'
            ? feed(100, 1000)
            : InventoryPurchase(
                farmId: 'farm',
                category: category,
                name: category,
                quantity: 100,
                unit: ['Probiotics', 'Minerals'].contains(category)
                    ? 'packets'
                    : 'kg',
                packageWeight: ['Probiotics', 'Minerals'].contains(category)
                    ? 1
                    : null,
                packageUnit: ['Probiotics', 'Minerals'].contains(category)
                    ? 'packets'
                    : null,
                price: 1000,
              );
        await repo.purchase(p, 'first-$category');
        final item = (await repo.stock(
          'farm',
        )).firstWhere((i) => i.category == category);
        await remove(
          item,
          95,
          'reduce-$category',
          unit: category == 'Feed' ? 'bags' : p.unit,
        );
        await repo.purchase(
          InventoryPurchase(
            farmId: p.farmId,
            category: p.category,
            name: p.name,
            brand: p.brand,
            feedNumber: p.feedNumber,
            quantity: 50,
            unit: p.unit,
            packageWeight: p.packageWeight,
            packageUnit: p.packageUnit,
            price: p.price,
          ),
          'second-$category',
        );
        final restocked = (await repo.stock(
          'farm',
        )).firstWhere((i) => i.category == category);
        final multiplier = category == 'Feed' ? 25 : 1;
        expect(restocked.total, 55 * multiplier);
        expect(restocked.remaining, restocked.total);
        expect(restocked.purchasedTotal, 150 * multiplier);
      }
    },
  );
  test('restock preserves one fixed bag size for the same feed', () async {
    await repo.purchase(feed(100, 1000), 'old-bags');
    var item = (await repo.stock('farm')).single;
    await remove(item, 95, 'use-bags');
    await repo.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Feed',
        name: 'Avanti',
        brand: 'Avanti',
        feedNumber: 2,
        quantity: 50,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 400,
      ),
      'new-size',
    );
    final items = await repo.stock('farm');
    expect(
      items.fold<double>(0, (sum, p) => sum + p.total / p.packageWeight!),
      55,
    );
    expect(
      items.fold<double>(0, (sum, p) => sum + p.remaining / p.packageWeight!),
      55,
    );
    expect(
      items.fold<double>(
        0,
        (sum, p) => sum + p.purchasedTotal / p.packageWeight!,
      ),
      150,
    );
  });
  test(
    'demo crop report keeps setup and nursery costs within the selected culture dates',
    () async {
      final start = seedDate(pond.stockingDate!);
      final crop = 'pond:$start';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode({
          ...pond.data,
          'total_pl_price_rupees': 1000,
          'transportation_other_expenses_rupees': 200,
        }),
      ]);
      await prefs.setStringList(NurseryShiftingRepository.demoKey, [
        jsonEncode({
          'source_pond_id': 'pond',
          'source_crop_id': 'pond',
          'destination_pond_id': 'other',
          'destination_crop_id': 'other',
          'shift_date': seedDate(today),
          'feed_cost_rupees': 0,
          'pl_cost_rupees': 100,
          'transport_cost_rupees': 20,
          'application_cost_rupees': 0,
          'other_cost_rupees': 0,
        }),
        jsonEncode({
          'source_pond_id': 'pond',
          'source_crop_id': 'pond',
          'destination_pond_id': 'older',
          'destination_crop_id': 'older',
          'shift_date': seedDate(
            pond.stockingDate!.subtract(const Duration(days: 1)),
          ),
          'feed_cost_rupees': 0,
          'pl_cost_rupees': 900,
          'transport_cost_rupees': 100,
          'application_cost_rupees': 0,
          'other_cost_rupees': 0,
        }),
      ]);
      final r = await repo.cropReport(crop);
      expect(r.costs['PL'], 900);
      expect(r.costs['Transportation'], 180);
      expect(r.total, 1080);
    },
  );
  test(
    'FIFO costs, breakdown retry, increases, decreases and oversell',
    () async {
      await repo.purchase(feed(4, 1000), 'purchase');
      await repo.purchase(feed(4, 1000), 'purchase');
      var item = (await repo.stock('farm')).single;
      expect(item.total, 100);
      expect(item.quantityLabel(item.total), '100 kg · 4 bags');
      await saveFeed(item, 75);
      await saveFeed(item, 75, sessions: [25, 25, 25, null]);
      expect((await repo.stock('farm')).single.remaining, 25);
      await repo.purchase(feed(2, 2000), 'purchase2');
      expect(
        (await repo.cropUsage(
          'pond:${seedDate(pond.stockingDate!)}',
        )).single['cost'],
        3000,
      );
      await saveFeed(item, 125);
      expect(
        (await repo.cropUsage(
          'pond:${seedDate(pond.stockingDate!)}',
        )).single['cost'],
        6000,
      );
      await saveFeed(item, 75);
      expect(
        (await repo.cropUsage(
          'pond:${seedDate(pond.stockingDate!)}',
        )).single['cost'],
        3000,
      );
      expect((await repo.stock('farm')).single.remaining, 75);
      await expectLater(saveFeed(item, 200), throwsFormatException);
      expect((await repo.stock('farm')).single.remaining, 75);
      expect(
        (await QuickInputRepository(demo: true).feedDay('pond', today)).total,
        75,
      );
    },
  );
  test('packaged treatment preserves cost and saves once', () async {
    await repo.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Probiotics',
        name: 'Bio mix',
        quantity: 10,
        unit: 'packets',
        packageWeight: .5,
        packageUnit: 'packets',
        price: 500,
      ),
      'bio',
    );
    final item = (await repo.stock('farm')).single;
    expect(item.total, 5);
    await repo.treatment(
      request: 'apply',
      pond: pond,
      date: today,
      item: item,
      quantity: 1.5,
    );
    await repo.treatment(
      request: 'apply',
      pond: pond,
      date: today,
      item: item,
      quantity: 1.5,
    );
    expect(
      (await repo.stock('farm')).single.quantityLabel(3.5),
      '3.5 kg · 7 packets',
    );
    final rows = (await SharedPreferences.getInstance()).getStringList(
      'aqualedger.demo.applications.v1',
    )!;
    expect(rows.length, 1);
    expect(jsonDecode(rows.single)['amount'], 150);
    expect((await repo.pondUsage('farm')).single['total_cost'], 150);
    await expectLater(
      repo.treatment(
        request: 'apply',
        pond: pond,
        date: today,
        item: item,
        quantity: 2,
      ),
      throwsFormatException,
    );
  });
  test(
    'feed inventory RPC carries product, daily total and no manual cost',
    () async {
      final requests = <Map<String, dynamic>>[];
      final client = SupabaseClient(
        'https://inventory.invalid',
        'public',
        httpClient: MockClient((r) async {
          expect(r.url.path, '/rest/v1/rpc/save_inventory_feed_record');
          requests.add(jsonDecode(r.body));
          return http.Response('', 204, request: r);
        }),
      );
      await InventoryRepository(demo: false, client: client).saveFeed(
        pond: pond,
        date: today,
        productId: 'catalog',
        inventoryProductId: 'stock',
        sessions: [10, null, null, null],
        total: 20,
        feedingTime: '08:00',
        notes: '',
      );
      expect(requests.single['p_inventory_product'], 'stock');
      expect(requests.single['p_total'], 20);
      expect(requests.single.containsKey('p_price'), false);
      await client.dispose();
    },
  );
  test(
    'manual feed returns stock, retries once and snapshots its own price',
    () async {
      await repo.purchase(feed(4, 1000), 'purchase');
      final item = (await repo.stock('farm')).single;
      await saveFeed(item, 25);
      Future<String> manual(DateTime date, double price) => repo.saveManualFeed(
        pond: pond,
        date: date,
        brand: 'Local brand',
        feedSize: 2,
        pricePerKg: price,
        sessions: [null, null, null, null],
        total: 25,
        feedingTime: '08:00',
        notes: 'Local feed',
      );
      final id = await manual(today, 50);
      expect(await manual(today, 50), id);
      expect((await repo.stock('farm')).single.remaining, 100);
      final day = await QuickInputRepository(demo: true).feedDay('pond', today);
      expect(day.rows, hasLength(1));
      expect(day.rows.single['inventory_product_id'], isNull);
      expect(day.rows.single['cost_snapshot'], 1250);
      expect(day.rows.single['feed_products']['stage'], 'FARMER_MANUAL');
      await manual(today.subtract(const Duration(days: 1)), 80);
      final unchanged = await QuickInputRepository(
        demo: true,
      ).feedDay('pond', today);
      expect(unchanged.rows.single['cost_snapshot'], 1250);
      final outsideUsage = (await repo.pondUsage('farm')).single;
      expect(outsideUsage['total_cost'], 0);
      expect(outsideUsage['has_unpriced'], isTrue);
      await saveFeed(item, 25);
      expect((await repo.stock('farm')).single.remaining, 75);
    },
  );
  test(
    'manual feed RPC sends activity price without editing admin prices',
    () async {
      final client = SupabaseClient(
        'https://inventory.invalid',
        'public',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/save_manual_feed_record');
          final params = jsonDecode(request.body);
          expect(params['p_brand'], 'Local brand');
          expect(params['p_feed_size'], 2);
          expect(params['p_price_per_kg'], 50);
          expect(params['p_sessions'], [0, 0, 0, 0]);
          return http.Response(
            '"manual-product"',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final id = await InventoryRepository(demo: false, client: client)
          .saveManualFeed(
            pond: pond,
            date: today,
            brand: ' Local brand ',
            feedSize: 2,
            pricePerKg: 50,
            sessions: [null, null, null, null],
            total: 25,
            feedingTime: '08:00',
            notes: '',
          );
      expect(id, 'manual-product');
      await client.dispose();
    },
  );
  test('name-only feed RPC needs no hidden brand, size, or price', () async {
    final client = SupabaseClient(
      'https://inventory.invalid',
      'public',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/save_named_feed_record');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload['p_feed_name'], 'Local shrimp feed');
        expect(payload['p_total'], 25);
        expect(payload['p_sessions'], [0, 0, 0, 0]);
        expect(payload.containsKey('p_brand'), isFalse);
        expect(payload.containsKey('p_feed_size'), isFalse);
        expect(payload.containsKey('p_price_per_kg'), isFalse);
        return http.Response(
          '"manual-name-product"',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    expect(
      await InventoryRepository(demo: false, client: client).saveNamedFeed(
        pond: pond,
        date: today,
        feedName: ' Local shrimp feed ',
        sessions: [null, null, null, null],
        total: 25,
        feedingTime: '08:00',
        notes: '',
      ),
      'manual-name-product',
    );
  });
  test(
    'simplified manual corrections keep old recorded prices and do not price a new day',
    () async {
      await repo.saveManualFeed(
        pond: pond,
        date: today,
        brand: 'Local brand',
        feedSize: 2,
        pricePerKg: 50,
        sessions: [null, null, null, null],
        total: 25,
        feedingTime: '08:00',
        notes: '',
      );
      await repo.saveNamedFeed(
        pond: pond,
        date: today,
        feedName: 'Local brand Feed 2',
        sessions: [null, null, null, null],
        total: 30,
        feedingTime: '08:00',
        notes: '',
      );
      final quick = QuickInputRepository(demo: true);
      expect(
        (await quick.feedDay('pond', today)).rows.single['cost_snapshot'],
        1500,
      );
      await repo.saveNamedFeed(
        pond: pond,
        date: today.subtract(const Duration(days: 1)),
        feedName: 'Local brand Feed 2',
        sessions: [null, null, null, null],
        total: 20,
        feedingTime: '08:00',
        notes: '',
      );
      expect(
        (await quick.feedDay(
          'pond',
          today.subtract(const Duration(days: 1)),
        )).rows.single['cost_snapshot'],
        isNull,
      );
      expect(
        (await quick.feedDay('pond', today)).rows.single['cost_snapshot'],
        1500,
      );
    },
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryRepositoryProvider.overrideWithValue(repo),
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Blue Farm')],
          ),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
          appRepositoryProvider.overrideWithValue(DemoAppRepository()),
          feedProductsProvider.overrideWith(
            (ref) async => const [
              FeedProductInfo(id: 'external', label: 'External feed (Kg)'),
            ],
          ),
        ],
        child: MaterialApp(theme: AquaTheme.light, home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('stock table and monthly pond consumption fit a small phone', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await repo.purchase(feed(28, 1000), 'purchase');
      final item = (await repo.stock('farm')).single;
      await saveFeed(item, 625);
    });
    await pump(
      tester,
      const InventoryWarehouseScreen(farm: FarmChoice('farm', 'Blue Farm')),
    );
    final stockRow = find.byKey(
      ValueKey('warehouse-product-${(await repo.stock('farm')).single.id}'),
    );
    expect(
      find.byKey(const ValueKey('warehouse-table-header-Feed')),
      findsOneWidget,
    );
    expect(find.text('Your stock'), findsOneWidget);
    expect(find.text('Product'), findsNothing);
    expect(find.text('Available'), findsNothing);
    expect(find.textContaining('Purchased:'), findsNothing);
    expect(
      find.descendant(of: stockRow, matching: find.text('75 kg')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: stockRow, matching: find.text('3 Bags')),
      findsOneWidget,
    );
    expect(find.text('Full stock breakdown'), findsNothing);
    expect(find.text('Record application'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('inventory-search')),
      'missing brand',
    );
    await tester.pumpAndSettle();
    expect(find.text('No products match your search.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('inventory-search')), '');
    await tester.pumpAndSettle();

    await pump(tester, const InventoryScreen());
    await tester.scrollUntilVisible(
      find.text('Pond One'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Pond One')),
      alignment: .3,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pond One'));
    await tester.pumpAndSettle();
    expect(find.byType(StoreMonthlyPondScreen), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('store-pond-month-footer-total')),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Monthly expenses'), findsOneWidget);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('store-pond-month-footer-total')),
          )
          .data,
      '₹25,000.00',
    );
    await tester.scrollUntilVisible(
      find.textContaining('625 kg'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('625 kg'), findsOneWidget);
    expect(find.text('Avanti · Feed 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('inline Store feed deducts once and survives reopening', (
    tester,
  ) async {
    await repo.purchase(feed(4, 1000), 'purchase');
    await pump(tester, Scaffold(body: QuickFeedForm(pond: pond)));
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '25');
    await saveRecordForm(tester);
    expect((await repo.stock('farm')).single.remaining, 75);
    expect(recordOptions(), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, Scaffold(body: QuickFeedForm(pond: pond)));
    expect(find.text('From Store'), findsNothing);
    expect(find.text('Quantity *'), findsOneWidget);
    await saveRecordForm(tester);
    expect(find.text('Save changes'), findsOneWidget);
    await tester.enterText(recordQuantity(), '30');
    await saveRecordForm(tester);
    expect((await repo.stock('farm')).single.remaining, 70);
    expect(tester.takeException(), isNull);
  });
  testWidgets('feed always uses the selected Store product and its cost', (
    tester,
  ) async {
    await repo.purchase(feed(4, 1000), 'purchase');
    await pump(tester, Scaffold(body: QuickFeedForm(pond: pond)));
    await addRecord(tester);
    await chooseRecordProduct(tester, 'Avanti · Feed 2');
    await tester.enterText(recordQuantity(), '25');
    await saveRecordForm(tester);
    final day = await QuickInputRepository(demo: true).feedDay('pond', today);
    expect(day.total, 25);
    expect(day.rows.single['cost_snapshot'], 1000);
    expect(day.rows.single['inventory_product_id'], isNotNull);
    expect((await repo.stock('farm')).single.remaining, 75);
    await saveRecordForm(tester);
    await tester.enterText(recordQuantity(), '30');
    await saveRecordForm(tester);
    expect(
      (await QuickInputRepository(demo: true).feedDay('pond', today)).total,
      30,
    );
    expect((await repo.stock('farm')).single.remaining, 70);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Store feed excludes other farms and rejects overselling', (
    tester,
  ) async {
    await repo.purchase(feed(4, 1000), 'purchase');
    await repo.purchase(
      InventoryPurchase(
        farmId: 'other-farm',
        category: 'Feed',
        name: 'Other brand',
        brand: 'Other brand',
        feedNumber: 3,
        quantity: 4,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 1000,
      ),
      'other',
    );
    await pump(tester, Scaffold(body: QuickFeedForm(pond: pond)));
    await addRecord(tester);
    await tester.tap(find.byType(AquaDropdownFormField<String>));
    await tester.pumpAndSettle();
    expect(find.textContaining('Other brand'), findsNothing);
    await tester.tap(find.textContaining('Avanti · Feed 2 ·').last);
    await tester.pumpAndSettle();
    await tester.enterText(recordQuantity(), '101');
    await saveRecordForm(tester);
    expect((await repo.stock('farm')).single.remaining, 100);
    expect(
      (await QuickInputRepository(demo: true).feedDay('pond', today)).rows,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('inline Store treatment uses its FIFO cost', (tester) async {
    await repo.purchase(
      InventoryPurchase(
        farmId: 'farm',
        category: 'Minerals',
        name: 'Mineral mix',
        quantity: 4,
        unit: 'bags',
        packageWeight: 25,
        packageUnit: 'bags',
        price: 4000,
      ),
      'mineral',
    );
    await pump(
      tester,
      Scaffold(
        body: QuickRecordForm(pond: pond, kind: QuickInputKind.treatment),
      ),
    );
    await addRecord(tester, feed: false);
    await chooseRecordProduct(tester, 'Mineral Mix');
    await tester.enterText(recordQuantity(), '5');
    await saveRecordForm(tester, feed: false);
    expect((await repo.stock('farm')).single.remaining, 95);
    final raw = (await SharedPreferences.getInstance()).getStringList(
      'aqualedger.demo.applications.v1',
    )!;
    expect(jsonDecode(raw.single)['amount'], 200);
    expect(tester.takeException(), isNull);
  });
  test('concurrent demo receipt retries add stock once', () async {
    await Future.wait([
      repo.purchase(feed(4, 1000), 'same'),
      repo.purchase(feed(4, 1000), 'same'),
    ]);
    expect((await repo.stock('farm')).single.total, 100);
  });
  testWidgets(
    'Add item converts bag counts to kg and cost then returns to stock',
    (tester) async {
      await pump(
        tester,
        const InventoryWarehouseScreen(farm: FarmChoice('farm', 'Blue Farm')),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add a Store Record'));
      await tester.pumpAndSettle();
      await chooseStoreCategory(tester, 'Feed');
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is AquaDropdownFormField<String> &&
              (w.key as ValueKey?)?.value.toString().startsWith(
                    'store-brand-',
                  ) ==
                  true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Avanthi').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is AquaDropdownFormField<String> &&
              (w.key as ValueKey?)?.value.toString().startsWith(
                    'Feed number-',
                  ) ==
                  true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      final bag = find.byType(AquaDropdownFormField<double>);
      await tester.scrollUntilVisible(
        bag,
        100,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -140));
      await tester.pumpAndSettle();
      await tester.tap(bag);
      await tester.pumpAndSettle();
      await tester.tap(find.text('25').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('inventory-quantity')),
        '28',
      );
      final price = find.byKey(const ValueKey('inventory-price'));
      await tester.ensureVisible(price);
      await tester.enterText(price, '1000');
      await tester.pumpAndSettle();
      expect(find.text('Quantity added'), findsOneWidget);
      expect(find.text('700 kg'), findsOneWidget);
      expect(find.textContaining('28,000.00'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add To Store'));
      await tester.pumpAndSettle();
      expect((await repo.stock('farm')).single.total, 700);
      expect(find.textContaining('Purchased:'), findsNothing);
      expect(find.text('28 Bags'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Probiotics form converts package counts to kg', (tester) async {
    await pump(
      tester,
      const InventoryWarehouseScreen(
        farm: FarmChoice('farm', 'Blue Farm'),
        initialCategory: 'Probiotics',
      ),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add a Store Record'));
    await tester.pumpAndSettle();
    await chooseStoreCategory(tester, 'Probiotics');
    await tester.enterText(
      find.byKey(const ValueKey('inventory-name')),
      'Soil probiotic',
    );
    for (final (prefix, value) in [
      ('Product Package Type-', 'Packet'),
      ('Enter in-', 'Kgs'),
    ]) {
      final dropdown = find.byWidgetPredicate(
        (w) =>
            w is AquaDropdownFormField<String> &&
            (w.key as ValueKey?)?.value.toString().startsWith(prefix) == true,
      );
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    await tester.enterText(
      find.byKey(const ValueKey('inventory-quantity')),
      '4',
    );
    final weight = find.byKey(const ValueKey('inventory-weight'));
    await tester.ensureVisible(weight);
    await tester.enterText(weight, '0.5');
    final price = find.byKey(const ValueKey('inventory-price'));
    await tester.ensureVisible(price);
    await tester.enterText(price, '125');
    await tester.pumpAndSettle();
    expect(find.text('Equivalent units'), findsOneWidget);
    expect(
      find.descendant(
        of: find
            .ancestor(
              of: find.text('Equivalent units'),
              matching: find.byType(Row),
            )
            .first,
        matching: find.text('4'),
      ),
      findsOneWidget,
    );
    expect(find.text('₹250.00'), findsOneWidget);
    await tester.tap(find.text('Add To Store'));
    await tester.pumpAndSettle();
    final item = (await repo.stock('farm')).single;
    expect(item.total, 2);
    expect(item.packageWeight, .5);
    expect(item.quantityLabel(item.remaining), '2 kg · 4 packets');
    expect(tester.takeException(), isNull);
  });
  for (final (category, hasStock) in [
    ('Feed', true),
    ('Feed', false),
    ('Probiotics', true),
  ]) {
    testWidgets(
      '$category store record only adds purchases with existing stock $hasStock',
      (tester) async {
        if (hasStock) {
          await repo.purchase(
            category == 'Feed'
                ? feed(2, 1000)
                : InventoryPurchase(
                    farmId: 'farm',
                    category: category,
                    name: 'Bio mix',
                    quantity: 4,
                    unit: 'packets',
                    packageWeight: .5,
                    packageUnit: 'packets',
                    price: 100,
                  ),
            'existing-purchase',
          );
        }
        final before = await repo.stock('farm');
        await pump(
          tester,
          InventoryWarehouseScreen(
            farm: const FarmChoice('farm', 'Blue Farm'),
            initialCategory: category,
          ),
        );
        await tester.tap(
          find.widgetWithText(FilledButton, 'Add a Store Record'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add a Store Record'), findsOneWidget);
        expect(find.text('Add To Store'), findsOneWidget);
        expect(find.byKey(const ValueKey('store-mode-true')), findsNothing);
        expect(find.byKey(const ValueKey('store-mode-false')), findsNothing);
        expect(find.text('Remove From Store'), findsNothing);
        expect(
          find.byKey(const ValueKey('inventory-remove-quantity')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('inventory-quantity')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('inventory-price')),
          150,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        expect(find.byKey(const ValueKey('inventory-price')), findsOneWidget);
        final after = await repo.stock('farm');
        expect(after.map((item) => item.id), before.map((item) => item.id));
        expect(
          after.map((item) => item.remaining),
          before.map((item) => item.remaining),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Feed table keeps distinct feed products separate with accurate available stock',
    (tester) async {
      await repo.purchase(feed(2, 1000), 'bags25');
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedNumber: 3,
          quantity: 1,
          unit: 'bags',
          packageWeight: 10,
          packageUnit: 'bags',
          price: 400,
        ),
        'bags10',
      );
      final item = (await repo.stock('farm')).first;
      await saveFeed(item, 15);
      await pump(
        tester,
        const InventoryWarehouseScreen(farm: FarmChoice('farm', 'Blue Farm')),
      );
      expect(find.text('Warehouse stock'), findsOneWidget);
      final variants = await repo.stock('farm');
      expect(variants, hasLength(2));
      for (final variant in variants) {
        final row = find.byKey(ValueKey('warehouse-product-${variant.id}'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(row, findsOneWidget);
        expect(
          find.descendant(
            of: row,
            matching: find.text('${inventoryNumber(variant.remaining)} kg'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(stockPackageCount(variant, variant.remaining)!),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('Total Bags'), findsNothing);
      expect(find.text('Full stock breakdown'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  for (final category in ['Probiotics', 'Minerals']) {
    testWidgets('$category table shows stock units above package equivalents', (
      tester,
    ) async {
      final unit = category == 'Probiotics' ? 'packets' : 'bags';
      await repo.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: category,
          name: 'Farm mix',
          quantity: 25,
          unit: unit,
          packageWeight: 4,
          packageUnit: unit,
          price: 1000,
        ),
        'mix',
      );
      final item = (await repo.stock('farm')).single;
      await remove(item, 5, 'remove-mix', unit: unit);
      await pump(
        tester,
        InventoryWarehouseScreen(
          farm: const FarmChoice('farm', 'Blue Farm'),
          initialCategory: category,
        ),
      );
      final row = find.byKey(ValueKey('warehouse-product-${item.id}'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final remaining = find.descendant(of: row, matching: find.text('80 kg'));
      final packages = find.descendant(
        of: row,
        matching: find.text('20 ${unit[0].toUpperCase()}${unit.substring(1)}'),
      );
      expect(remaining, findsOneWidget);
      expect(packages, findsOneWidget);
      expect(
        tester.getTopLeft(packages).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(remaining).dy),
      );
      expect(find.text('100 kg'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  test('old backend errors use the visible Store name', () {
    expect(
      inventoryError(
        const PostgrestException(
          message: 'This item is not in your inventory.',
        ),
      ),
      'This item is not in your Store.',
    );
  });
}
