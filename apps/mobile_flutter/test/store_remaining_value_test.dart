import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

InventoryPurchase _feed(double bags, double price) => InventoryPurchase(
  farmId: 'farm',
  category: 'Feed',
  name: 'Avanti',
  brand: 'Avanti',
  feedNumber: 2,
  quantity: bags,
  unit: 'bags',
  packageWeight: 25,
  packageUnit: 'bags',
  price: price,
);

Map<String, dynamic> _product(String id) => {
  'id': id,
  'farm_id': 'farm',
  'name': id,
  'category': 'Chemicals',
  'unit': 'kg',
  'total': 3,
  'remaining': 1,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'pond feeding and corrections value the actual remaining FIFO allocations',
    () async {
      final repository = InventoryRepository(demo: true);
      final today = DateTime.now();
      final pond = QuickPond({
        'id': 'pond',
        'name': 'Value Pond',
        'farm_id': 'farm',
        'stocking_date': seedDate(today.subtract(const Duration(days: 5))),
        'purchased_pl': 10000,
        'bonus_pl': 0,
        'status': 'ACTIVE',
        'check_tray_count': 3,
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      await repository.purchase(_feed(1, 1000), 'first');
      await repository.purchase(_feed(1, 2000), 'second');
      final item = (await repository.stock('farm')).single;
      Future<void> feed(double quantity) => repository.saveFeed(
        pond: pond,
        date: today,
        productId: item.feedProductId,
        inventoryProductId: item.id,
        sessions: const [null, null, null, null],
        total: quantity,
        feedingTime: '08:00',
        notes: '',
      );
      await feed(30);
      expect((await repository.stock('farm')).single.remainingValue, 1600);
      await feed(15);
      final corrected = (await repository.stock('farm')).single;
      expect(corrected.remaining, 35);
      expect(corrected.remainingValue, 2400);
    },
  );

  test(
    'remaining value follows differently priced FIFO lots and removals',
    () async {
      final repository = InventoryRepository(demo: true);
      await repository.purchase(_feed(2, 1000), 'first');
      await repository.purchase(_feed(2, 2000), 'second');
      var item = (await repository.stock('farm')).single;
      expect(item.remaining, 100);
      expect(item.remainingValue, 6000);
      await repository.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 60,
        unit: 'kg',
        request: 'partial-removal',
      );
      item = (await repository.stock('farm')).single;
      expect(item.remaining, 40);
      expect(item.remainingValue, 3200);
      expect(item.purchasedTotal, 100);
      await repository.removeStock(
        farmId: 'farm',
        productId: item.id,
        quantity: 40,
        unit: 'kg',
        request: 'exhaust',
      );
      await repository.setProductArchived(
        farmId: 'farm',
        productId: item.id,
        archived: true,
      );
      item = (await repository.stock('farm')).single;
      expect(item.remainingValue, 0);
      expect(item.isArchived, isTrue);
      await repository.purchase(_feed(1, 3000), 'restock');
      final restocked = (await repository.stock('farm')).single;
      expect(restocked.id, item.id);
      expect(restocked.isArchived, isFalse);
      expect(restocked.remainingValue, 3000);
    },
  );

  test(
    'free stock is zero and proportional lot values keep precision',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode({
          'products': [
            _product('fractional'),
            _product('free'),
            _product('empty'),
          ],
          'receipts': [
            {
              'product_id': 'fractional',
              'quantity': 3,
              'remaining': 1,
              'cost': 1,
            },
            {
              'product_id': 'fractional',
              'quantity': 3,
              'remaining': 1,
              'cost': 1,
            },
            {'product_id': 'free', 'quantity': 3, 'remaining': 3, 'cost': 0},
          ],
        }),
      );
      final items = {
        for (final item in await InventoryRepository(demo: true).stock('farm'))
          item.id: item,
      };
      expect(items['fractional']!.remainingValue, closeTo(2 / 3, 1e-12));
      expect(items['free']!.remainingValue, 0);
      expect(items['empty']!.remainingValue, 0);
    },
  );

  test(
    'unpriced active receipt makes a product unknown while exhausted legacy lots do not',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode({
          'products': [_product('unknown'), _product('known')],
          'receipts': [
            {
              'product_id': 'unknown',
              'quantity': 3,
              'remaining': 1,
              'cost': 10,
            },
            {'product_id': 'unknown', 'quantity': 3, 'remaining': 1},
            {'product_id': 'known', 'quantity': 3, 'remaining': 0},
            {'product_id': 'known', 'quantity': 3, 'remaining': 1, 'cost': 12},
          ],
        }),
      );
      final items = {
        for (final item in await InventoryRepository(demo: true).stock('farm'))
          item.id: item,
      };
      expect(items['unknown']!.remainingValue, isNull);
      expect(items['known']!.remainingValue, 4);
    },
  );

  for (final role in ['MANAGER', 'WORKER']) {
    test(
      '$role cannot read remaining stock prices, including zero-cost balances',
      () async {
        final repository = InventoryRepository(demo: true);
        await repository.purchase(_feed(1, 1000), 'priced');
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'aqualedger.demo.account-phone.v1',
          '+919999999999',
        );
        await prefs.setString('aqualedger.demo.role.919999999999.v1', role);
        final item = (await repository.stock('farm')).single;
        expect(item.remaining, 25);
        expect(item.remainingValue, isNull);
        expect(item.data['remaining_value'], isNull);
      },
    );
  }

  test(
    'live stock supports a priced value, hidden value and older server response',
    () async {
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_inventory_stock');
          expect(jsonDecode(request.body), {'p_farm': 'farm'});
          return http.Response(
            jsonEncode([
              {..._product('priced'), 'remaining_value': 1234.56},
              {..._product('free'), 'remaining_value': 0},
              {..._product('hidden'), 'remaining_value': null},
              _product('legacy'),
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final items = await InventoryRepository(
        demo: false,
        client: client,
      ).stock('farm');
      expect(items.map((item) => item.remainingValue), [
        1234.56,
        0,
        null,
        null,
      ]);
    },
  );
}
