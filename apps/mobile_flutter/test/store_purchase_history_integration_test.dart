import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/data/store_purchase_history_provider.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final today = storePlToday();
  late InventoryRepository inventory;
  late StorePlRepository pl;

  StorePlRecord record({String farm = 'farm', DateTime? date}) => StorePlRecord(
    farmId: farm,
    date: date ?? today,
    removing: false,
    purchasedPl: 1000,
    bonusPl: 100,
    eachPrice: '0.3',
    totalPrice: '300',
    transportationCharges: '50',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'aqualedger.demo.account-phone.v1': '919999999999',
      'aqualedger.demo.role.919999999999.v1': 'OWNER',
      'aqualedger.demo.farmer-name.v1': 'Ravi',
    });
    inventory = InventoryRepository(demo: true);
    pl = StorePlRepository(demo: true, inventory: inventory);
  });

  test(
    'saved PL purchases retain invoice, dates and the original actor',
    () async {
      final date = today.subtract(const Duration(days: 2));
      final id = await pl.save(record(date: date), 'pl-add');
      await pl.save(record(farm: 'other-farm'), 'other-farm-add');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.farmer-name.v1',
        'New profile name',
      );

      final purchase = (await pl.purchaseHistory('farm')).single;
      expect(purchase.id, id);
      expect(purchase.category, 'PL Purchase');
      expect(purchase.name, 'PL');
      expect(purchase.unit, 'PL');
      expect(purchase.quantity, 1100);
      expect(purchase.purchaseQuantity, 1100);
      expect(purchase.purchaseUnit, 'PL');
      expect(purchase.purchaseDate, date);
      expect(purchase.addedAt, isNotNull);
      expect(purchase.totalPrice, 350);
      expect(purchase.previousQuantity, 0);
      expect(purchase.quantityAfter, 1100);
      expect(purchase.actorName, 'Ravi');
      expect(purchase.actorRole, 'Farm owner');
      expect(purchase.data['purchased_pl'], 1000);
      expect(purchase.data['bonus_pl'], 100);
      expect(purchase.data['each_price'], '0.3');
      expect(purchase.data['total_price'], '300.00');
      expect(purchase.data['transportation_charges'], '50.00');
    },
  );

  test(
    'PL removals, pond allocations and cycle returns are not purchases',
    () async {
      final purchaseId = await pl.save(record(), 'pl-add');
      await pl.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 110,
          eachPrice: '0.3',
          totalPrice: '33',
        ),
        'old-removal',
      );
      final allocation = await pl.demoStocking(
        farm: 'farm',
        request: 'crop',
        total: 220,
        date: today,
        fromStore: true,
        cycleKeys: const [],
        create: (value) async => value,
      );
      await pl.demoEditStocking(
        farm: 'farm',
        crop: 'crop',
        request: 'crop-return',
        purchased: allocation.purchased,
        bonus: allocation.bonus,
        total: 110,
        fromStore: true,
        landedCost: allocation.landedCost,
        cycleKeys: const [],
        save: (value) async => value,
      );

      expect(await pl.editHistory('farm'), hasLength(4));
      expect((await pl.balance('farm')).totalPl, 880);
      expect((await pl.purchaseHistory('farm')).map((row) => row.id), [
        purchaseId,
      ]);
    },
  );

  test(
    'member PL history includes quantities without owner financial fields',
    () async {
      await pl.save(record(), 'pl-add');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.account-phone.v1', '918888888888');
      for (final role in ['MANAGER', 'WORKER']) {
        await prefs.setString('aqualedger.demo.role.918888888888.v1', role);
        final purchase = (await pl.purchaseHistory('farm')).single;
        expect(purchase.quantity, 1100);
        expect(purchase.totalPrice, isNull);
        expect(purchase.data['each_price'], isNull);
        expect(purchase.data['total_price'], isNull);
        expect(purchase.data['transportation_charges'], isNull);
        expect(purchase.data['landed_unit_cost'], isNull);
        expect(purchase.actorName, 'Ravi');
        expect(purchase.actorRole, 'Farm owner');
      }
    },
  );

  test(
    'journal combines real inventory and PL ledgers and refreshes PL additions',
    () async {
      await inventory.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '2',
          quantity: 25,
          unit: 'kg',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1000,
          recordDate: today.subtract(const Duration(days: 1)),
        ),
        'feed-add',
      );
      final plId = await pl.save(record(), 'pl-add');
      final container = ProviderContainer(
        overrides: [
          inventoryRepositoryProvider.overrideWithValue(inventory),
          storePlRepositoryProvider.overrideWithValue(pl),
        ],
      );
      addTearDown(container.dispose);
      container.listen(storePurchaseHistoryProvider('farm'), (_, _) {});

      final rows = await container.read(
        storePurchaseHistoryProvider('farm').future,
      );
      expect(rows.map((row) => row.id), [plId, 'feed-add']);
      expect(
        (await container.read(
          storeStockHistoryProvider('farm').future,
        )).map((row) => row.category),
        ['Feed'],
      );

      final laterId = await pl.save(record(), 'next-pl-add');
      container.invalidate(storePlPurchaseHistoryProvider('farm'));
      final refreshed = await container.read(
        storePurchaseHistoryProvider('farm').future,
      );
      expect(
        refreshed.map((row) => row.id),
        containsAll([plId, laterId, 'feed-add']),
      );
      expect(refreshed, hasLength(3));
    },
  );

  test(
    'live PL history pages through mixed edits and preserves missing snapshots',
    () async {
      final offsets = <int>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_store_edit_history');
          final params = jsonDecode(request.body) as Map;
          final offset = params['p_offset'] as int;
          offsets.add(offset);
          expect(params['p_farm'], 'farm');
          expect(params['p_limit'], 100);
          final rows = offset == 0
              ? [
                  for (var i = 0; i < 98; i++)
                    {'id': 'feed-$i', 'kind': 'purchase'},
                  {'id': 'removed', 'kind': 'pl_removal'},
                  {
                    'id': 'returned',
                    'kind': 'pl_purchase',
                    'crop_linked': true,
                  },
                ]
              : [
                  {
                    'id': 'actual-pl',
                    'kind': 'pl_purchase',
                    'category': 'PL Purchase',
                    'name': 'PL',
                    'unit': 'PL',
                    'quantity': 1100,
                    'purchased_pl': 1000,
                    'bonus_pl': 100,
                    'purchase_quantity': 1100,
                    'purchase_unit': 'PL',
                    'record_date': '2026-10-23',
                    'created_at': '2026-10-25T06:00:00Z',
                    'total_cost': 350,
                    'total_price': 300,
                    'transportation_charges': 50,
                    'each_price': 0.3,
                    'actor_name': 'Ravi',
                    'crop_linked': false,
                  },
                ];
          return http.Response(
            jsonEncode(rows),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = StorePlRepository(demo: false, client: client);
      final purchase = (await live.purchaseHistory('farm')).single;

      expect(offsets, [0, 100]);
      expect(purchase.id, 'actual-pl');
      expect(purchase.purchaseDate, DateTime(2026, 10, 23));
      expect(purchase.addedAt, DateTime.utc(2026, 10, 25, 6));
      expect(purchase.actorName, 'Ravi');
      expect(purchase.totalPrice, 350);
      expect(purchase.previousQuantity, isNull);
      expect(purchase.quantityAfter, isNull);
      expect(purchase.data['purchased_pl'], 1000);
      expect(purchase.data['bonus_pl'], 100);
      expect(purchase.data['total_price'], 300);
      expect(purchase.data['transportation_charges'], 50);
      expect(purchase.data['each_price'], .3);
    },
  );
}
