import 'dart:convert';

import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final today = DateTime(2026, 11, 7);
  late StorePlRepository repository;
  StorePlRecord record({
    String farm = 'farm',
    int purchased = 100,
    int bonus = 20,
    bool removing = false,
    DateTime? date,
  }) => StorePlRecord(
    farmId: farm,
    date: date ?? today,
    removing: removing,
    purchasedPl: purchased,
    bonusPl: bonus,
    eachPrice: '1',
    totalPrice: '$purchased',
    transportationCharges: '0',
  );
  Future<Map<String, int>> available() async => {
    for (final purchase in await repository.availablePurchases('farm'))
      purchase.id: purchase.data['remaining_quantity'] as int,
  };
  Future<({int purchased, int bonus, String landedCost})> stock(
    String crop,
    int total,
  ) => repository.demoStocking(
    farm: 'farm',
    request: crop,
    total: total,
    date: today,
    fromStore: true,
    cycleKeys: [],
    create: (allocation) async => allocation,
  );
  Future<({int purchased, int bonus, String landedCost})> reduce(
    String crop,
    String request,
    ({int purchased, int bonus, String landedCost}) allocation,
    int total,
  ) => repository.demoEditStocking(
    farm: 'farm',
    crop: crop,
    request: request,
    purchased: allocation.purchased,
    bonus: allocation.bonus,
    total: total,
    fromStore: true,
    landedCost: allocation.landedCost,
    cycleKeys: [],
    save: (allocation) async => allocation,
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = StorePlRepository(demo: true, today: () => today);
  });

  test(
    'available receipts include bonus-only remainders and omit depleted lots',
    () async {
      final first = await repository.save(record(), 'first');
      final second = await repository.save(
        record(bonus: 0, date: today.subtract(const Duration(days: 3))),
        'second',
      );
      await repository.save(record(removing: true, bonus: 0), 'legacy-removal');
      expect(await available(), {first: 20, second: 100});
      final history = await repository.purchaseHistory('farm');
      expect(history.map((row) => row.quantity), [100, 120]);
      final partial = (await repository.availablePurchases(
        'farm',
      )).singleWhere((row) => row.id == first);
      expect(partial.data['remaining_purchased_pl'], 0);
      expect(partial.data['remaining_bonus_pl'], 20);
      await repository.save(record(removing: true), 'drain');
      expect(await available(), isEmpty);
      expect(await repository.purchaseHistory('farm'), hasLength(2));
    },
  );

  test(
    'crop returns restore original receipts through repeated reductions and reuse',
    () async {
      final first = await repository.save(record(), 'first');
      final second = await repository.save(record(), 'second');
      final allocation = await stock('crop-a', 180);
      expect(await available(), {second: 60});
      final third = await repository.save(record(bonus: 10), 'third');
      final reduced = await reduce('crop-a', 'return-a', allocation, 120);
      expect(await available(), {first: 60, second: 60, third: 110});
      final reducedAgain = await reduce('crop-a', 'return-b', reduced, 60);
      expect(await available(), {first: 120, second: 60, third: 110});
      final before = await repository.balance('farm');
      await stock('crop-b', 60);
      final after = await repository.balance('farm');
      final totals = await available();
      expect(totals.values.reduce((a, b) => a + b), after.totalPl);
      expect(after.totalPl, before.totalPl - 60);
      await reduce('crop-a', 'return-c', reducedAgain, 0);
      expect((await repository.purchaseHistory('farm')), hasLength(3));
      expect((await available()).keys, unorderedEquals([first, second, third]));
      final costBeforeQuery = (await repository.balance('farm')).remainingCost;
      await repository.availablePurchases('farm');
      expect((await repository.balance('farm')).remainingCost, costBeforeQuery);
    },
  );

  test(
    'purchase edits and other farms keep correct component availability',
    () async {
      final first = await repository.save(record(), 'first');
      await repository.save(record(farm: 'other', purchased: 10000), 'other');
      await repository.save(
        record(removing: true, purchased: 60, bonus: 10),
        'legacy-removal',
      );
      await repository.editRecord(
        farmId: 'farm',
        recordId: first,
        date: today.subtract(const Duration(days: 1)),
        purchasedPl: 120,
        bonusPl: 30,
        expectedRevision: 0,
        request: 'edit-first',
      );
      expect(await available(), {first: 80});
      final purchase = (await repository.availablePurchases('farm')).single;
      expect(purchase.quantity, 150);
      expect(purchase.data['remaining_purchased_pl'], 60);
      expect(purchase.data['remaining_bonus_pl'], 20);
      expect(
        (await repository.availablePurchases('other')).single.quantity,
        10020,
      );
    },
  );

  test(
    'unallocatable crop returns fail instead of fabricating available stock',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '${StorePlRepository.demoKey}:demo',
        jsonEncode([
          {
            'id': 'bad-return',
            'request': 'bad-return',
            'edit_crop_id': 'missing-crop',
            'payload': record().rpcParams('bad-return'),
          },
        ]),
      );
      await expectLater(
        repository.availablePurchases('farm'),
        throwsFormatException,
      );
    },
  );

  test(
    'live availability merges exact remaining counts without dropping history',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(
            request.url.path,
            '/rest/v1/rpc/get_store_pl_available_purchases',
          );
          expect(jsonDecode(request.body), {'p_farm': 'farm'});
          return http.Response(
            '[{"id":"available","remaining_purchased_pl":10,"remaining_bonus_pl":2,"remaining_quantity":12}]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final history = [
        for (final id in ['depleted', 'available'])
          StoreStockAddition({
            'id': id,
            'category': 'PL Purchase',
            'name': 'PL',
            'unit': 'PL',
            'quantity': 120,
            'purchased_pl': 100,
            'bonus_pl': 20,
          }),
      ];
      final rows = await StorePlRepository(
        demo: false,
        client: client,
      ).availablePurchases('farm', purchases: history);
      expect(rows.single.id, 'available');
      expect(rows.single.quantity, 120);
      expect(rows.single.data['remaining_quantity'], 12);
      expect(history, hasLength(2));
      await expectLater(
        StorePlRepository(
          demo: false,
          client: client,
        ).availablePurchases('farm', purchases: []),
        throwsFormatException,
      );
    },
  );

  test(
    'live projections reject inconsistent or overdrawn receipt quantities',
    () async {
      var response = <String, dynamic>{};
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode([response]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(client.dispose);
      final live = StorePlRepository(demo: false, client: client);
      final history = [
        StoreStockAddition({
          'id': 'purchase',
          'category': 'PL Purchase',
          'name': 'PL',
          'unit': 'PL',
          'quantity': 120,
          'purchased_pl': 100,
          'bonus_pl': 20,
        }),
      ];
      for (final invalid in [
        {
          'remaining_purchased_pl': -1,
          'remaining_bonus_pl': 2,
          'remaining_quantity': 1,
        },
        {
          'remaining_purchased_pl': 1.5,
          'remaining_bonus_pl': 2,
          'remaining_quantity': 3.5,
        },
        {
          'remaining_purchased_pl': 10,
          'remaining_bonus_pl': 2,
          'remaining_quantity': 11,
        },
        {
          'remaining_purchased_pl': 101,
          'remaining_bonus_pl': 0,
          'remaining_quantity': 101,
        },
        {
          'remaining_purchased_pl': 10,
          'remaining_bonus_pl': 21,
          'remaining_quantity': 31,
        },
        {
          'remaining_purchased_pl': 0,
          'remaining_bonus_pl': 0,
          'remaining_quantity': 0,
        },
      ]) {
        response = {'id': 'purchase', ...invalid};
        await expectLater(
          live.availablePurchases('farm', purchases: history),
          throwsFormatException,
        );
      }
      response = {
        'id': 'purchase',
        'remaining_purchased_pl': 10,
        'remaining_bonus_pl': 2,
        'remaining_quantity': 12,
        'name': 'wrong',
        'total_cost': 99999,
        'quantity': 999999,
      };
      final purchase = (await live.availablePurchases(
        'farm',
        purchases: history,
      )).single;
      expect(purchase.name, 'PL');
      expect(purchase.quantity, 120);
      expect(purchase.totalPrice, isNull);
    },
  );
}
