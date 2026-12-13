import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_edit_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final today = storePlToday();
  late InventoryRepository repo;
  late QuickPond pond;

  setUp(() async {
    pond = QuickPond({
      'id': 'pond',
      'name': 'Pond One',
      'farm_id': 'farm',
      'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
      'purchased_pl': 10000,
      'bonus_pl': 0,
      'status': 'ACTIVE',
    });
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
    });
    repo = InventoryRepository(demo: true);
  });

  Future<void> purchase(
    String id,
    double kilograms, {
    required int daysAgo,
    double bagPrice = 1000,
  }) => repo.purchase(
    InventoryPurchase(
      farmId: 'farm',
      category: 'Feed',
      name: 'Avanti',
      brand: 'Avanti',
      feedCode: '2',
      recordDate: today.subtract(Duration(days: daysAgo)),
      quantity: kilograms,
      unit: 'kg',
      packageWeight: 25,
      packageUnit: 'bags',
      price: bagPrice,
    ),
    id,
  );

  Future<void> consume(double cumulativeKilograms) async {
    final product = (await repo.stock('farm')).single;
    await repo.saveFeed(
      pond: pond,
      date: today,
      productId: product.feedProductId,
      inventoryProductId: product.id,
      sessions: const [null, null, null, null],
      total: cumulativeKilograms,
      feedingTime: '08:00',
      notes: '',
    );
  }

  Future<Map<String, StoreEditEntry>> purchases() async => {
    for (final row in await repo.editHistory('farm'))
      if (row.kind == 'purchase') row.id: row,
  };

  test(
    'four receipts retain partial stock and exhaust the oldest two first',
    () async {
      await purchase('first', 50, daysAgo: 4);
      await consume(20);
      expect((await purchases())['first']!.remaining, 30);

      await purchase('second', 40, daysAgo: 3, bagPrice: 1250);
      await consume(35);
      var receipts = await purchases();
      expect(receipts['first']!.remaining, 15);
      expect(receipts['second']!.remaining, 40);
      expect(
        receipts.values.where((row) => row.remaining! > 0).map((row) => row.id),
        unorderedEquals(['first', 'second']),
      );

      await purchase('third', 60, daysAgo: 2, bagPrice: 1500);
      await purchase('fourth', 70, daysAgo: 1, bagPrice: 1750);
      await consume(90);
      receipts = await purchases();
      expect(receipts, hasLength(4));
      expect(receipts['first']!.remaining, 0);
      expect(receipts['second']!.remaining, 0);
      expect(receipts['third']!.remaining, 60);
      expect(receipts['fourth']!.remaining, 70);
      expect(
        receipts.values.where((row) => row.remaining! > 0).map((row) => row.id),
        unorderedEquals(['third', 'fourth']),
      );

      final stock = (await repo.stock('farm')).single;
      expect(stock.remaining, 130);
      expect(stock.purchasedTotal, 220);
      expect(stock.remainingValue, 8500);
      expect(
        receipts.values.fold<double>(0, (sum, row) => sum + row.remaining!),
        stock.remaining,
      );
      expect((await repo.pondUsage('farm')).single['total_cost'], 4000);
      // Exhausted receipts remain in Purchase History for reviewing and editing.
      expect(await repo.stockHistory('farm'), hasLength(4));
    },
  );

  test(
    'backdating a later purchase does not put it before the older receipt',
    () async {
      await purchase('received-first', 50, daysAgo: 1);
      await purchase('received-second-backdated', 40, daysAgo: 3);
      await consume(60);
      final receipts = await purchases();
      expect(receipts['received-first']!.remaining, 0);
      expect(receipts['received-second-backdated']!.remaining, 30);
      expect(
        receipts['received-second-backdated']!.recordDate!.isBefore(
          receipts['received-first']!.recordDate!,
        ),
        isTrue,
      );
      expect((await repo.stock('farm')).single.remaining, 30);
    },
  );

  test(
    'restricted roles can read remaining receipts without edit or price access',
    () async {
      await purchase('depleted', 50, daysAgo: 2);
      await purchase('remaining', 40, daysAgo: 1);
      await consume(60);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.account-phone.v1', '919000000001');
      for (final role in ['MANAGER', 'WORKER']) {
        await prefs.setString('aqualedger.demo.role.919000000001.v1', role);
        final receipts = await purchases();
        expect(receipts, hasLength(2), reason: role);
        expect(receipts['depleted']!.remaining, 0, reason: role);
        expect(receipts['remaining']!.remaining, 30, reason: role);
        for (final receipt in receipts.values) {
          expect(receipt.canEdit, isFalse, reason: role);
          expect(receipt.canEditPrice, isFalse, reason: role);
          expect(receipt.totalCost, isNull, reason: role);
          expect(receipt.data['unit_cost'], isNull, reason: role);
        }
      }
    },
  );

  test('fractional use leaves an exhausted receipt at exact zero', () async {
    await purchase('fractional-first', .3, daysAgo: 2);
    await consume(.1);
    await purchase('fractional-second', .2, daysAgo: 1);
    await consume(.3);
    final receipts = await purchases();
    expect(receipts['fractional-first']!.remaining, 0);
    expect(receipts['fractional-second']!.remaining, .2);
    expect(
      receipts.values.where((row) => row.remaining! > 0).map((row) => row.id),
      ['fractional-second'],
    );
  });
}
