import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_purchase_availability.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  final today = DateTime(india.year, india.month, india.day);
  final purchaseDay = today.subtract(const Duration(days: 2));
  final beforePurchase = purchaseDay.subtract(const Duration(days: 1));
  final pond = QuickPond({
    'id': 'pond',
    'farm_id': 'farm',
    'name': 'Pond A',
    'status': 'ACTIVE',
    'stocking_date': seedDate(today.subtract(const Duration(days: 20))),
    'purchased_pl': 10000,
    'bonus_pl': 0,
    'area_square_meters': 4000,
  });
  late InventoryRepository repo;
  InventoryPurchase purchase(
    String category,
    DateTime day, {
    double quantity = 10,
    double price = 100,
  }) => InventoryPurchase(
    farmId: 'farm',
    category: category,
    name: category == 'Feed' ? 'CP' : 'Bio',
    brand: category == 'Feed' ? 'CP' : null,
    feedNumber: category == 'Feed' ? 2 : null,
    recordDate: day,
    quantity: quantity,
    unit: 'kg',
    packageWeight: 1,
    packageUnit: 'bags',
    price: price,
  );
  Future<PondRecordEntry> save(
    InventoryItem item,
    DateTime day, {
    String id = 'entry',
    double quantity = 1,
    String? expectedRevision,
  }) async => (await repo.saveRecordEntries(pond, [
    PondRecordEntry(
      id: id,
      date: day,
      name: item.name,
      quantity: quantity,
      session: item.category == 'Feed' ? 1 : null,
      feedProductId: item.feedProductId,
      inventoryProductId: item.id,
      unit: item.unit,
      expectedRevision: expectedRevision,
    ),
  ], feed: item.category == 'Feed')).single;
  Future<Map<String, dynamic>> readState() async =>
      jsonDecode(
            (await SharedPreferences.getInstance()).getString(
              InventoryRepository.demoKey,
            )!,
          )
          as Map<String, dynamic>;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = InventoryRepository(demo: true);
  });

  for (final category in inventoryCategories) {
    test(
      '$category cannot be used before its chosen Store purchase day',
      () async {
        await repo.purchase(purchase(category, purchaseDay), 'receipt');
        final item = (await repo.stock('farm')).single;
        await expectLater(
          save(item, beforePurchase),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'date explanation',
              '${item.name} was added to Store on '
                  '${DateFormat('d MMM yyyy').format(purchaseDay)}, '
                  "but You're trying to consume on "
                  '${DateFormat('d MMM yyyy').format(beforePurchase)}.',
            ),
          ),
        );
        expect((await repo.stock('farm')).single.remaining, 10);
        expect(
          await repo.recordEntries(
            pond,
            feed: category == 'Feed',
            date: beforePurchase,
          ),
          isEmpty,
        );
        await save(item, purchaseDay);
        expect((await repo.stock('farm')).single.remaining, 9);
      },
    );
  }

  test(
    'later restock cannot fund an earlier day after older stock is exhausted',
    () async {
      await repo.purchase(
        purchase('Minerals', beforePurchase, quantity: 1),
        'old',
      );
      await repo.purchase(purchase('Minerals', purchaseDay), 'later');
      final item = (await repo.stock('farm')).single;
      await save(item, beforePurchase, id: 'first');
      await expectLater(
        save(item, beforePurchase, id: 'second'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'later restock shortage',
            'Not enough Store stock purchased on or before the usage date. '
                'Choose a later date, add eligible stock, unblock a purchase, or reduce the quantity.',
          ),
        ),
      );
      expect((await repo.stock('farm')).single.remaining, 10);
    },
  );

  test('FIFO skips a too-new lot even when it was entered first', () async {
    await repo.purchase(purchase('Probiotics', purchaseDay, price: 100), 'new');
    await repo.purchase(
      purchase('Probiotics', beforePurchase, price: 200),
      'old',
    );
    final item = (await repo.stock('farm')).single;
    await save(item, beforePurchase);
    final savedState = await readState();
    expect(
      (savedState['usage'] as List).single['allocations'].single['receipt'],
      'old',
    );
    expect((savedState['usage'] as List).single['cost'], 20);
  });

  test('date-only correction before purchase fails atomically', () async {
    await repo.purchase(purchase('Supplements', purchaseDay), 'receipt');
    final item = (await repo.stock('farm')).single;
    final saved = await save(item, purchaseDay);
    final before = (await SharedPreferences.getInstance()).getString(
      InventoryRepository.demoKey,
    );
    await expectLater(
      save(item, beforePurchase, expectedRevision: saved.revision),
      throwsFormatException,
    );
    expect(
      (await SharedPreferences.getInstance()).getString(
        InventoryRepository.demoKey,
      ),
      before,
    );
    expect(
      (await repo.recordEntries(pond, feed: false)).single.date,
      purchaseDay,
    );
  });

  test(
    'moving earlier reallocates too-new lots from eligible remaining receipts',
    () async {
      await repo.purchase(purchase('Supplements', purchaseDay), 'new');
      final item = (await repo.stock('farm')).single;
      final saved = await save(item, purchaseDay);
      await repo.purchase(
        purchase('Supplements', beforePurchase, price: 200),
        'old',
      );
      await save(item, beforePurchase, expectedRevision: saved.revision);
      final savedState = await readState();
      final usage = (savedState['usage'] as List).single;
      expect(usage['allocations'].single['receipt'], 'old');
      expect(usage['cost'], 20);
      expect((savedState['receipts'] as List).first['remaining'], 10);
      expect((await repo.stock('farm')).single.remaining, 19);
    },
  );

  test('a purchase cannot move after the pond usage it supplied', () async {
    await repo.purchase(purchase('Minerals', purchaseDay), 'receipt');
    final item = (await repo.stock('farm')).single;
    await save(item, purchaseDay);
    await expectLater(
      repo.editPurchase(
        farmId: 'farm',
        receiptId: 'receipt',
        quantity: 10,
        unit: 'kg',
        recordDate: today,
        expectedRevision: 0,
        request: 'edit-purchase',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'purchase explanation',
          contains('purchase date cannot be later'),
        ),
      ),
    );
  });

  test('legacy receipt availability uses India local addition day', () {
    final history = [
      StoreStockAddition({
        'id': 'legacy',
        'product_id': 'product',
        'name': 'Bio',
        'category': 'Supplements',
        'quantity': 5,
        'received_at': '2026-11-30T20:00:00Z',
      }),
    ];
    expect(
      () => validateStorePurchaseDates(history, [
        (productId: 'product', date: DateTime(2026, 11, 30), quantity: 1.0),
      ]),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'legacy local date explanation',
          'Bio was added to Store on 1 Dec 2026, '
              "but You're trying to consume on 30 Nov 2026.",
        ),
      ),
    );
    validateStorePurchaseDates(history, [
      (productId: 'product', date: DateTime(2026, 12, 1), quantity: 5.0),
    ]);
  });

  test(
    'first purchase is the earliest chosen day, not the first history row',
    () {
      StoreStockAddition addition(
        String id,
        String productId,
        String? recordDate,
      ) => StoreStockAddition({
        'id': id,
        'product_id': productId,
        'name': 'Mineral Mix',
        'category': 'Minerals',
        'quantity': 10,
        'record_date': ?recordDate,
      });
      final history = [
        addition('newer', 'stock', '2026-12-10'),
        addition('unrelated', 'other', '2026-11-01'),
        addition('unknown', 'stock', null),
        addition('earliest', 'stock', '2026-12-01'),
      ];
      expect(firstStorePurchaseDate(history, 'stock'), DateTime(2026, 12, 1));
      expect(firstStorePurchaseDate(history, 'missing'), isNull);
      expect(
        storePurchaseDateMessage(
          history,
          productId: 'stock',
          productName: 'Mineral Mix',
          consumptionDate: DateTime(2026, 11, 30, 23, 59),
        ),
        'Mineral Mix was added to Store on 1 Dec 2026, '
        "but You're trying to consume on 30 Nov 2026.",
      );
      expect(
        storePurchaseDateMessage(
          history,
          productId: 'stock',
          productName: 'Mineral Mix',
          consumptionDate: DateTime(2026, 12, 1, 23, 59),
        ),
        isNull,
      );
      validateStorePurchaseDates(history, [
        (productId: 'stock', date: DateTime(2026, 12, 5), quantity: 10.0),
      ]);
    },
  );

  test(
    'purchase date explanation precedes the ordinary stock shortage',
    () async {
      await repo.purchase(purchase('Supplements', purchaseDay), 'receipt');
      final item = (await repo.stock('farm')).single;
      await expectLater(
        save(item, beforePurchase, quantity: 11),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'date explanation before quantity shortage',
            '${item.name} was added to Store on '
                '${DateFormat('d MMM yyyy').format(purchaseDay)}, '
                "but You're trying to consume on "
                '${DateFormat('d MMM yyyy').format(beforePurchase)}.',
          ),
        ),
      );
      expect((await repo.stock('farm')).single.remaining, 10);
      await expectLater(
        save(item, purchaseDay, quantity: 11),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'ordinary shortage unchanged',
            'Not enough stock. Reduce the quantity or add stock first.',
          ),
        ),
      );
    },
  );

  test(
    'live backdated treatment fails before save RPC using existing Store history',
    () async {
      final paths = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          expect(request.url.path, '/rest/v1/rpc/get_store_stock_history');
          return http.Response(
            jsonEncode([
              {
                'id': 'receipt',
                'product_id': 'stock',
                'category': 'Supplements',
                'name': 'Bio',
                'quantity': 10,
                'record_date': seedDate(purchaseDay),
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      await expectLater(
        InventoryRepository(
          demo: false,
          client: client,
        ).saveRecordEntries(pond, [
          PondRecordEntry(
            id: 'application',
            date: beforePurchase,
            name: 'Bio',
            quantity: 1,
            inventoryProductId: 'stock',
            unit: 'kg',
          ),
        ], feed: false),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'live preflight explanation',
            'Bio was added to Store on '
                '${DateFormat('d MMM yyyy').format(purchaseDay)}, '
                "but You're trying to consume on "
                '${DateFormat('d MMM yyyy').format(beforePurchase)}.',
          ),
        ),
      );
      expect(paths, ['/rest/v1/rpc/get_store_stock_history']);
    },
  );

  test('multiple pending uses share the quantity purchased by their day', () {
    final history = [
      StoreStockAddition({
        'id': 'receipt',
        'product_id': 'stock',
        'name': 'Bio',
        'category': 'Minerals',
        'quantity': 5,
        'record_date': seedDate(purchaseDay),
      }),
    ];
    expect(
      () => validateStorePurchaseDates(history, [
        (productId: 'stock', date: purchaseDay, quantity: 3.0),
        (productId: 'stock', date: purchaseDay, quantity: 3.0),
      ]),
      throwsFormatException,
    );
  });
}
