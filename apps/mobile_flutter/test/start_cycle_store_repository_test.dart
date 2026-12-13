import 'dart:convert';

import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> cyclePond(String id, {String farm = 'farm'}) => {
  'id': id,
  'farm_id': farm,
  'name': 'Pond $id',
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'stocking_date': null,
  'purchased_pl': 0,
  'bonus_pl': 0,
  'check_tray_count': 0,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime today;
  late StorePlRepository store;
  late QuickInputRepository repository;

  setUp(() {
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(cyclePond('A')),
        jsonEncode(cyclePond('B')),
      ],
    });
    store = StorePlRepository(
      demo: true,
      accountId: 'farmer-a',
      today: () => today,
    );
    repository = QuickInputRepository(
      demo: true,
      storePl: store,
      today: () => today,
    );
  });

  Future<void> purchase({int purchased = 100, int bonus = 20}) => store.save(
    StorePlRecord(
      farmId: 'farm',
      date: today,
      removing: false,
      purchasedPl: purchased,
      bonusPl: bonus,
      eachPrice: '0.3',
      totalPrice: calculatedPlTotal(purchased, '0.3'),
      transportationCharges: '5',
    ),
    'purchase',
  );

  Future<void> start({
    String pond = 'A',
    String request = 'cycle-a',
    int total = 60,
    int trays = 3,
    bool? fromStore = true,
    DateTime? date,
    double? previousFeed,
    QuickPond? choice,
  }) => repository.createCycle(
    choice ?? QuickPond(cyclePond(pond)),
    requestId: request,
    totalSeed: total,
    stockingDate: date ?? today,
    batchMonth: today,
    trays: trays,
    hatchery: 'Test Hatchery',
    species: Species.vannamei,
    fromStore: fromStore,
    previousFeedKg: previousFeed,
  );

  Future<List<Map<String, dynamic>>> savedRows(String key) async =>
      ((await SharedPreferences.getInstance()).getStringList(key) ?? [])
          .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
          .toList();

  Future<void> expectUnstocked(String pond) async {
    final saved = (await repository.ponds()).singleWhere((p) => p.id == pond);
    expect(saved.stocked, isFalse);
    expect(await SeedRepository(demo: true).stocks(pond), isEmpty);
  }

  test(
    'PL and transport cost follow total PL into ponds without duplication',
    () async {
      await store.save(
        StorePlRecord(
          farmId: 'farm',
          date: today,
          removing: false,
          purchasedPl: 200000,
          bonusPl: 50000,
          eachPrice: '0.35',
          totalPrice: calculatedPlTotal(200000, '0.35'),
          transportationCharges: '25000',
        ),
        'purchase-costed',
      );
      expect((await store.balance('farm')).remainingCost, '95000.00');
      await start(total: 100000);
      await start(total: 100000);
      final pond = (await repository.ponds()).singleWhere((p) => p.id == 'A');
      expect(pond.data['total_pl_price_rupees'], 38000);
      expect(pond.data['transportation_other_expenses_rupees'], 0);
      final crop = (await savedRows(QuickInputRepository.cyclesKey)).single;
      expect(crop['total_pl_price_rupees'], 38000);
      expect(crop['transportation_other_expenses_rupees'], 0);
      final available = await store.balance('farm');
      expect(available.totalPl, 150000);
      expect(available.remainingCost, '57000.00');
    },
  );

  test(
    'historical invoice overrides and later purchases conserve their costs',
    () async {
      await store.save(
        StorePlRecord(
          farmId: 'farm',
          date: today,
          removing: false,
          purchasedPl: 200000,
          bonusPl: 50000,
          eachPrice: '0.35',
          totalPrice: '75000',
          transportationCharges: '25000',
        ),
        'old-purchase',
      );
      await start(total: 100000);
      expect((await store.balance('farm')).remainingCost, '60000.00');
      await store.save(
        StorePlRecord(
          farmId: 'farm',
          date: today,
          removing: false,
          purchasedPl: 100000,
          bonusPl: 0,
          eachPrice: '1',
          totalPrice: '100000',
          transportationCharges: '0',
        ),
        'new-purchase',
      );
      await start(pond: 'B', request: 'cycle-b', total: 100000);
      final ponds = await repository.ponds();
      expect(
        ponds.singleWhere((p) => p.id == 'A').data['total_pl_price_rupees'],
        40000,
      );
      expect(
        ponds.singleWhere((p) => p.id == 'B').data['total_pl_price_rupees'],
        64000,
      );
      await start(
        total: 100000,
      ); // Original allocation remains stable after new costs.
      final balance = await store.balance('farm');
      expect(balance.totalPl, 150000);
      expect(balance.remainingCost, '96000.00');
    },
  );

  test(
    'partial allocations round to paise and empty stock retains no value',
    () async {
      await store.save(
        StorePlRecord(
          farmId: 'farm',
          date: today,
          removing: false,
          purchasedPl: 1,
          bonusPl: 2,
          eachPrice: '0.01',
          totalPrice: '0.01',
          transportationCharges: '0',
        ),
        'tiny-purchase',
      );
      await start(total: 1);
      await start(pond: 'B', request: 'cycle-b', total: 1);
      final ponds = await repository.ponds();
      expect(
        ponds.singleWhere((p) => p.id == 'A').data['total_pl_price_rupees'],
        0,
      );
      expect(
        ponds.singleWhere((p) => p.id == 'B').data['total_pl_price_rupees'],
        .01,
      );
      await store.remove(
        StorePlRemoval(
          farmId: 'farm',
          date: today,
          quantity: 1,
          eachPrice: '9',
          totalPrice: '9',
        ),
        'drain',
      );
      expect((await store.balance('farm')).totalPl, 0);
      expect((await store.balance('farm')).remainingCost, '0.00');
    },
  );

  test(
    'Store stocking splits purchased and bonus and retries debit once',
    () async {
      await purchase();
      await start();
      await start();
      final balance = await store.balance('farm');
      expect(balance.purchasedPl, 50);
      expect(balance.bonusPl, 10);
      final pond = (await repository.ponds()).first;
      expect(pond.data['purchased_pl'], 50);
      expect(pond.data['bonus_pl'], 10);
      expect(pond.active, isTrue);
      final stocks = await SeedRepository(demo: true).stocks('A');
      expect(stocks, hasLength(1));
      expect(stocks.single.purchased, 50);
      expect(stocks.single.bonus, 10);
      final cycles = await savedRows(QuickInputRepository.cyclesKey);
      expect(cycles, hasLength(1));
      expect(cycles.single['from_store'], isTrue);
      final prefs = await SharedPreferences.getInstance();
      final ledger =
          jsonDecode(prefs.getString('${StorePlRepository.demoKey}:farmer-a')!)
              as List;
      expect(ledger, hasLength(2));
      final debit = ledger.last['payload'] as Map;
      expect(debit['p_removing'], isTrue);
      expect(debit['p_date'], seedDate(today));
      expect(debit['p_each_price'], '0');
      expect(debit['p_total_price'], '0.00');
      expect(debit['p_transport'], '0.00');
    },
  );

  test('taking all PL preserves the full purchased and bonus split', () async {
    await purchase(purchased: 100, bonus: 23);
    await start(total: 123);
    await start(total: 123);
    expect((await store.balance('farm')).totalPl, 0);
    final stock = (await SeedRepository(demo: true).stocks('A')).single;
    expect(stock.purchased, 100);
    expect(stock.bonus, 23);
  });

  test(
    'No starts without a Store balance and accepts manual tray counts',
    () async {
      await start(fromStore: false, total: 24000, trays: 17);
      final pond = (await repository.ponds()).first;
      expect(pond.data['purchased_pl'], 24000);
      expect(pond.data['bonus_pl'], 0);
      expect(pond.trayCount, 17);
      expect((await store.balance('farm')).totalPl, 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('${StorePlRepository.demoKey}:farmer-a'), isNull);
      expect(
        (await savedRows(QuickInputRepository.cyclesKey)).single['from_store'],
        isFalse,
      );
    },
  );

  test('No never reads or changes an unrelated corrupt PL ledger', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '${StorePlRepository.demoKey}:farmer-a',
      'unreadable',
    );
    await start(fromStore: false);
    expect((await repository.ponds()).first.active, isTrue);
    expect(
      prefs.getString('${StorePlRepository.demoKey}:farmer-a'),
      'unreadable',
    );
  });

  test(
    'insufficient Store PL leaves all pond records and ledger unchanged',
    () async {
      await purchase();
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getString('${StorePlRepository.demoKey}:farmer-a');
      await expectLater(start(total: 121), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 120);
      expect(prefs.getString('${StorePlRepository.demoKey}:farmer-a'), before);
      await expectUnstocked('A');
      expect(await savedRows(QuickInputRepository.cyclesKey), isEmpty);
    },
  );

  test(
    'DOC 2 requires previous feed and failed validation returns Store PL',
    () async {
      await purchase();
      final date = today.subtract(const Duration(days: 2));
      await expectLater(start(date: date), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 120);
      await expectUnstocked('A');
      expect(await savedRows(QuickInputRepository.cyclesKey), isEmpty);
      await start(date: date, previousFeed: 0);
      final cycle = (await savedRows(QuickInputRepository.cyclesKey)).single;
      expect(cycle['previous_feed_kg'], 0);
      expect(cycle['registration_kind'], 'EXISTING_CROP');
      expect((await store.balance('farm')).totalPl, 60);
    },
  );

  test('DOC 1 does not require previous feed', () async {
    await start(
      fromStore: false,
      date: today.subtract(const Duration(days: 1)),
    );
    expect((await repository.ponds()).first.active, isTrue);
    expect(
      (await savedRows(
        QuickInputRepository.cyclesKey,
      )).single['previous_feed_kg'],
      isNull,
    );
  });

  test(
    'changing source or other retry details never changes a saved debit',
    () async {
      await purchase();
      await start();
      await expectLater(start(fromStore: false), throwsFormatException);
      await expectLater(start(total: 61), throwsFormatException);
      await expectLater(start(trays: 4), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 60);
      expect(await savedRows(QuickInputRepository.cyclesKey), hasLength(1));
      expect(await SeedRepository(demo: true).stocks('A'), hasLength(1));
    },
  );

  test(
    'changing a saved No cycle to Yes rolls back its attempted debit',
    () async {
      await purchase();
      await start(fromStore: false);
      await expectLater(start(), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 120);
      expect(
        (await savedRows(QuickInputRepository.cyclesKey)).single['from_store'],
        isFalse,
      );
    },
  );

  test(
    'a running pond refuses a second cycle without consuming Store PL',
    () async {
      await purchase();
      await start(fromStore: false);
      await expectLater(start(request: 'another-cycle'), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 120);
      expect(await SeedRepository(demo: true).stocks('A'), hasLength(1));
    },
  );

  test('an existing zero-price manual removal cannot become a cycle', () async {
    await purchase();
    await store.save(
      StorePlRecord(
        farmId: 'farm',
        date: today,
        removing: true,
        purchasedPl: 50,
        bonusPl: 10,
        eachPrice: '0',
        totalPrice: '0',
        transportationCharges: '0',
      ),
      'cycle-a',
    );
    await expectLater(start(), throwsFormatException);
    expect((await store.balance('farm')).totalPl, 60);
    await expectUnstocked('A');
    expect(await savedRows(QuickInputRepository.cyclesKey), isEmpty);
  });

  test('a farm mismatch cannot debit another farm for the pond', () async {
    await purchase();
    await expectLater(
      start(choice: QuickPond(cyclePond('A', farm: 'other-farm'))),
      throwsFormatException,
    );
    expect((await store.balance('farm')).totalPl, 120);
    await expectUnstocked('A');
  });

  test('Store balance belongs to the injected signed-in account', () async {
    await purchase();
    final otherStore = StorePlRepository(
      demo: true,
      accountId: 'farmer-b',
      today: () => today,
    );
    repository = QuickInputRepository(
      demo: true,
      storePl: otherStore,
      today: () => today,
    );
    await expectLater(start(), throwsFormatException);
    expect((await store.balance('farm')).totalPl, 120);
    expect((await otherStore.balance('farm')).totalPl, 0);
    await expectUnstocked('A');
  });

  test('concurrent cycles cannot overdraw the same Store PL', () async {
    await purchase();
    Future<Object?> result(Future<void> future) =>
        future.then<Object?>((_) => null, onError: (Object error) => error);
    final results = await Future.wait([
      result(start(total: 80)),
      result(start(pond: 'B', request: 'cycle-b', total: 80)),
    ]);
    expect(results.where((r) => r == null), hasLength(1));
    expect(results.whereType<FormatException>(), hasLength(1));
    expect((await store.balance('farm')).totalPl, 40);
    expect(await savedRows(QuickInputRepository.cyclesKey), hasLength(1));
    expect((await repository.ponds()).where((p) => p.active), hasLength(1));
  });

  test('Store removals and cycle starts share one PL write lock', () async {
    await purchase();
    final remove = StorePlRecord(
      farmId: 'farm',
      date: today,
      removing: true,
      purchasedPl: 80,
      bonusPl: 0,
      eachPrice: '0',
      totalPrice: '0',
      transportationCharges: '0',
    );
    Future<Object?> result(Future<dynamic> future) =>
        future.then<Object?>((_) => null, onError: (Object error) => error);
    final results = await Future.wait([
      result(start(total: 80)),
      result(store.save(remove, 'manual-removal')),
    ]);
    expect(results.where((r) => r == null), hasLength(1));
    expect(results.whereType<FormatException>(), hasLength(1));
    final available = await store.balance('farm');
    expect(available.totalPl, 40);
    expect(available.purchasedPl, greaterThanOrEqualTo(0));
    expect(available.bonusPl, greaterThanOrEqualTo(0));
  });

  test(
    'failed local writes restore PL and all three crop record keys',
    () async {
      await purchase();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(SeedRepository.stockKey, ['{"historic":true}']);
      await prefs.setStringList(QuickInputRepository.cyclesKey, [
        '{"old":true}',
      ]);
      final keys = [
        QuickInputRepository.pondsKey,
        SeedRepository.stockKey,
        QuickInputRepository.cyclesKey,
      ];
      final snapshots = {for (final key in keys) key: prefs.getStringList(key)};
      final ledger = prefs.getString('${StorePlRepository.demoKey}:farmer-a');
      await expectLater(
        store.demoStocking<void>(
          farm: 'farm',
          request: 'failed-cycle',
          total: 60,
          date: today,
          fromStore: true,
          cycleKeys: keys,
          create: (_) async {
            for (final key in keys) {
              await prefs.setStringList(key, ['{"partial":true}']);
            }
            throw const FormatException('Simulated failed cycle save.');
          },
        ),
        throwsFormatException,
      );
      for (final entry in snapshots.entries) {
        expect(prefs.getStringList(entry.key), entry.value);
      }
      expect(prefs.getString('${StorePlRepository.demoKey}:farmer-a'), ledger);
      expect((await store.balance('farm')).totalPl, 120);
    },
  );

  test('tray counts outside 1 through 100 cannot save', () async {
    for (final trays in [0, 101]) {
      await expectLater(
        start(fromStore: false, trays: trays),
        throwsFormatException,
      );
    }
    await start(fromStore: false, trays: 100);
    expect((await repository.ponds()).first.trayCount, 100);
  });

  for (final role in ['MANAGER', 'WORKER']) {
    test('$role cannot start a cycle or consume Store PL', () async {
      await purchase();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+919999999999',
      );
      await prefs.setString('aqualedger.demo.role.919999999999.v1', role);
      await expectLater(start(), throwsFormatException);
      await expectLater(start(fromStore: false), throwsFormatException);
      expect((await store.balance('farm')).totalPl, 120);
      await expectUnstocked('A');
    });
  }

  for (final source in [false, true]) {
    test('live explicit source $source uses atomic Start Cycle RPC', () async {
      final calls = <http.Request>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          calls.add(request);
          return http.Response(
            jsonEncode('cycle-id'),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      repository = QuickInputRepository(demo: false, client: client);
      await start(fromStore: source, trays: 17);
      expect(calls.single.url.path, '/rest/v1/rpc/start_pond_cycle');
      expect(jsonDecode(calls.single.body), {
        'p_pond_id': 'A',
        'p_request_id': 'cycle-a',
        'p_total_seed': 60,
        'p_stocking_date': seedDate(today),
        'p_batch_month': seedDate(DateTime(today.year, today.month)),
        'p_check_trays': 17,
        'p_hatchery': 'Test Hatchery',
        'p_species': 'VANNAMEI',
        'p_previous_feed_kg': null,
        'p_from_store': source,
      });
    });
  }

  for (final code in ['PGRST202', '42883']) {
    test(
      'missing Start Cycle SQL $code fails clearly without an unsafe fallback',
      () async {
        var calls = 0;
        final client = SupabaseClient(
          'https://example.invalid',
          'test-key',
          httpClient: MockClient((request) async {
            calls++;
            return http.Response(
              jsonEncode({'code': code, 'message': 'Function not found'}),
              404,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }),
        );
        addTearDown(client.dispose);
        repository = QuickInputRepository(demo: false, client: client);
        await expectLater(
          start(),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('requires a database update'),
            ),
          ),
        );
        expect(calls, 1);
      },
    );
  }
}
