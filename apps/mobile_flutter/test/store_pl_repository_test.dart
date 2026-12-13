import 'dart:convert';

import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final today = DateTime(2026, 10, 22);
  StorePlRecord record({
    String farm = 'farm',
    DateTime? date,
    bool removing = false,
    int purchased = 1000,
    int bonus = 100,
    String each = '0.3',
    String total = '300',
    String transport = '50',
  }) => StorePlRecord(
    farmId: farm,
    date: date ?? today,
    removing: removing,
    purchasedPl: purchased,
    bonusPl: bonus,
    eachPrice: each,
    totalPrice: total,
    transportationCharges: transport,
  );

  late StorePlRepository repo;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = StorePlRepository(demo: true, today: () => today);
  });

  StorePlRemoval removal({
    int quantity = 550,
    String each = '0.4',
    String? total,
    String farm = 'farm',
  }) => StorePlRemoval(
    farmId: farm,
    date: today,
    quantity: quantity,
    eachPrice: each,
    totalPrice: total ?? calculatedPlTotal(quantity, each),
  );

  test('landed cost shares invoice and transport across all PL', () {
    expect(calculatedPlTotal(200000, '0.35'), '70000.00');
    expect(calculatedPlLandedCost('75000', '25000'), '100000.00');
    expect(calculatedPlEffectivePrice(250000, '100000'), '0.4');
    expect(calculatedPlEffectivePrice(3, '1'), '0.333333');
    expect(calculatedPlEffectivePrice(3, '0.01'), '0.003333');
    expect(() => calculatedPlEffectivePrice(0, '0'), throwsFormatException);
    expect(allocatedPlCost(3, 1, '0.01'), '0.00');
    expect(allocatedPlCost(2, 1, '0.01'), '0.01');
    expect(allocatedPlCost(1, 1, '0.01'), '0.01');
  });

  test('aggregate removal validates its total and canonical RPC payload', () {
    final value = removal();
    value.validate(today: today);
    expect(value.rpcParams('request'), {
      'p_request': 'request',
      'p_farm': 'farm',
      'p_date': '2026-10-22',
      'p_quantity': 550,
      'p_each_price': '0.4',
      'p_total_price': '220.00',
    });
    for (final invalid in [
      removal(quantity: 0),
      removal(total: '1'),
      removal(quantity: storePlMaximumQuantity + 1, each: '0', total: '0'),
      removal(farm: ''),
    ]) {
      expect(() => invalid.validate(today: today), throwsFormatException);
    }
  });

  test('removal price cannot change the weighted carrying cost', () async {
    await repo.save(record(), 'add'); // 1,100 PL cost ₹350.
    final id = await repo.remove(removal(each: '9'), 'remove');
    expect(await repo.remove(removal(each: '9.000000'), 'remove'), id);
    final balance = await repo.balance('farm');
    expect(balance.purchasedPl, 500);
    expect(balance.bonusPl, 50);
    expect(balance.remainingCost, '175.00');
    await expectLater(
      repo.remove(removal(quantity: 551), 'oversell'),
      throwsFormatException,
    );
    await expectLater(
      repo.remove(removal(each: '8'), 'remove'),
      throwsFormatException,
    );
    await repo.remove(removal(), 'drain');
    expect((await repo.balance('farm')).totalPl, 0);
    expect((await repo.balance('farm')).remainingCost, '0.00');
  });

  test(
    'aggregate removal serializes competing writers and duplicate IDs',
    () async {
      await repo.save(record(), 'add');
      final ids = await Future.wait([
        repo.remove(removal(), 'same'),
        repo.remove(removal(), 'same'),
      ]);
      expect(ids.first, ids.last);
      final results = await Future.wait([
        repo.remove(removal(), 'a').then((_) => true).catchError((_) => false),
        repo.remove(removal(), 'b').then((_) => true).catchError((_) => false),
      ]);
      expect(results.where((ok) => ok), hasLength(1));
      expect((await repo.balance('farm')).remainingCost, '0.00');
    },
  );

  test(
    'legacy removals replay cost then new additions use remaining value',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '${StorePlRepository.demoKey}:demo',
        jsonEncode([
          {
            'id': 'old-add',
            'request': 'old-add',
            'payload': record().rpcParams('old-add'),
          },
          {
            'id': 'old-remove',
            'request': 'old-remove',
            'payload': record(
              purchased: 500,
              bonus: 50,
              removing: true,
              total: '999',
              transport: '99',
            ).rpcParams('old-remove'),
          },
        ]),
      );
      expect((await repo.balance('farm')).remainingCost, '175.00');
      await repo.save(
        record(purchased: 450, bonus: 0, total: '225', transport: '0'),
        'new-add',
      );
      expect((await repo.balance('farm')).totalPl, 1000);
      expect((await repo.balance('farm')).remainingCost, '400.00');
      await repo.remove(removal(quantity: 400, each: '0'), 'new-remove');
      expect((await repo.balance('farm')).totalPl, 600);
      expect((await repo.balance('farm')).remainingCost, '240.00');
    },
  );

  test(
    'aggregate and legacy removal request IDs cannot be interchanged',
    () async {
      await repo.save(record(), 'add');
      await repo.remove(removal(), 'aggregate');
      await expectLater(
        repo.save(
          record(removing: true, purchased: 500, bonus: 50),
          'aggregate',
        ),
        throwsFormatException,
      );
      await expectLater(repo.remove(removal(), 'add'), throwsFormatException);
      await expectLater(repo.remove(removal(), ''), throwsFormatException);
    },
  );

  test('rupees and paise conversions preserve all six canonical decimals', () {
    expect(plPriceInRupees('30', true), '0.3');
    expect(plPriceInRupees('19.9999', true), '0.199999');
    expect(plPriceInRupees('000.300000', false), '0.3');
    expect(plPriceInRupees('.30', false), '0.3');
    expect(plPriceInRupees('1.', false), '1');
    expect(plPriceInRupees('.30', true), '0.003');
    expect(plPriceFromRupees('0.199999', paise: true), '19.9999');
    expect(plPriceFromRupees('19.9999', paise: false), '19.9999');
    expect(plPriceFromRupees('0', paise: true), '0');
    expect(plPriceInRupees('999999999999.9999', true), '9999999999.999999');
    for (final value in ['0.000001', '0.003', '0.31', '123.456789']) {
      expect(
        plPriceInRupees(plPriceFromRupees(value, paise: true), true),
        value,
      );
    }
  });

  test(
    'price and money validation rejects precision loss and invalid amounts',
    () {
      for (final value in [
        '',
        '.',
        '-1',
        '1e2',
        '1,000',
        'NaN',
        '₹1',
        '1.0000001',
      ]) {
        expect(() => plPriceInRupees(value, false), throwsFormatException);
      }
      expect(() => plPriceInRupees('1.00001', true), throwsFormatException);
      expect(
        () => plPriceInRupees('10000000000', false),
        throwsFormatException,
      );
      expect(
        () => plPriceInRupees('1000000000000', true),
        throwsFormatException,
      );
      expect(normalizePlMoney('001.2'), '1.20');
      expect(normalizePlMoney('9999999999.99'), '9999999999.99');
      expect(() => normalizePlMoney('1.001'), throwsFormatException);
      expect(() => normalizePlMoney('10000000000'), throwsFormatException);
    },
  );

  test(
    'charged total uses purchased quantity and exact half-up paise rounding',
    () {
      expect(calculatedPlTotal(1000, '0.3'), '300.00');
      expect(calculatedPlTotal(1, '0.005'), '0.01');
      expect(calculatedPlTotal(1, '0.004999'), '0.00');
      expect(calculatedPlTotal(1, '0.195'), '0.20');
      expect(calculatedPlTotal(3, '0.335'), '1.01');
      expect(calculatedPlTotal(999999999, '0.000001'), '1000.00');
      expect(() => calculatedPlTotal(999999999, '1000'), throwsFormatException);
      expect(() => calculatedPlTotal(-1, '0.3'), throwsFormatException);
    },
  );

  test(
    'date uses India midnight and accepts only purchase dates through today',
    () {
      expect(
        storePlToday(now: DateTime.utc(2026, 10, 21, 18, 29, 59)),
        DateTime(2026, 10, 21),
      );
      expect(storePlToday(now: DateTime.utc(2026, 10, 21, 18, 30)), today);
      record(date: DateTime(2000)).validate(today: today);
      record(date: today).validate(today: today);
      expect(
        () => record(date: DateTime(1999, 12, 31)).validate(today: today),
        throwsFormatException,
      );
      expect(
        () => record(date: DateTime(2026, 10, 23)).validate(today: today),
        throwsFormatException,
      );
    },
  );

  test('add requires purchased PL, removal permits bonus-only quantities', () {
    expect(
      () => record(purchased: 0, bonus: 10).validate(today: today),
      throwsFormatException,
    );
    record(purchased: 0, bonus: 10, removing: true).validate(today: today);
    for (final bad in [
      record(purchased: -1),
      record(bonus: -1),
      record(purchased: storePlMaximumQuantity + 1),
      record(bonus: storePlMaximumQuantity + 1),
      record(purchased: 0, bonus: 0, removing: true),
      record(farm: ''),
      record(each: '-0.3'),
      record(total: '0.001'),
      record(transport: '-1'),
    ]) {
      expect(() => bad.validate(today: today), throwsFormatException);
    }
  });

  test(
    'manual price overrides are preserved separately from bonus and transport',
    () async {
      final purchase = record(total: '285.75', transport: '20.25');
      expect(purchase.totalPl, 1100);
      expect(purchase.rpcParams('request'), {
        'p_request': 'request',
        'p_farm': 'farm',
        'p_date': '2026-10-22',
        'p_removing': false,
        'p_purchased': 1000,
        'p_bonus': 100,
        'p_each_price': '0.3',
        'p_total_price': '285.75',
        'p_transport': '20.25',
      });
      await repo.save(purchase, 'override');
      expect((await repo.balance('farm')).totalPl, 1100);
    },
  );

  test(
    'demo partial removals subtract purchased and bonus balances individually',
    () async {
      await repo.save(record(), 'add');
      await repo.save(
        record(purchased: 200, bonus: 30, removing: true),
        'remove',
      );
      final balance = await repo.balance('farm');
      expect(balance.purchasedPl, 800);
      expect(balance.bonusPl, 70);
      expect(balance.totalPl, 870);
      await expectLater(
        repo.save(
          record(purchased: 0, bonus: 71, removing: true),
          'too-many-bonus',
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.save(
          record(purchased: 801, bonus: 0, removing: true),
          'too-many-paid',
        ),
        throwsFormatException,
      );
      expect((await repo.balance('farm')).totalPl, 870);
      await repo.save(
        record(purchased: 0, bonus: 70, removing: true),
        'bonus-only',
      );
      expect((await repo.balance('farm')).bonusPl, 0);
    },
  );

  test(
    'stable retries save once and reject changed payloads or farms',
    () async {
      final id = await repo.save(record(), 'same');
      expect(
        await repo.save(record(each: '0.300000', total: '300.00'), 'same'),
        id,
      );
      await expectLater(
        repo.save(record(total: '299'), 'same'),
        throwsFormatException,
      );
      await expectLater(
        repo.save(record(farm: 'other'), 'same'),
        throwsFormatException,
      );
      await expectLater(
        repo.save(record(date: DateTime(2026, 10, 21)), 'same'),
        throwsFormatException,
      );
      expect((await repo.balance('farm')).totalPl, 1100);
      expect((await repo.balance('other')).totalPl, 0);
      await expectLater(repo.save(record(), ''), throwsFormatException);
    },
  );

  test(
    'simultaneous writers cannot oversell and duplicate requests deduct once',
    () async {
      await repo.save(record(), 'add');
      final removal = record(purchased: 500, bonus: 50, removing: true);
      final same = await Future.wait([
        repo.save(removal, 'same'),
        repo.save(removal, 'same'),
      ]);
      expect(same.first, same.last);
      expect((await repo.balance('farm')).totalPl, 550);
      final results = await Future.wait([
        repo.save(removal, 'one').then((_) => true).catchError((_) => false),
        repo.save(removal, 'two').then((_) => true).catchError((_) => false),
      ]);
      expect(results.where((value) => value), hasLength(1));
      expect((await repo.balance('farm')).totalPl, 0);
    },
  );

  test(
    'ledger is farm and account scoped and never changes pond or seed stock',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('aqualedger.demo.inventory.v1', '{"sentinel":1}');
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        'pond-sentinel',
      ]);
      await prefs.setStringList(SeedRepository.purchaseKey, ['seed-sentinel']);
      await prefs.setStringList(SeedRepository.stockKey, ['stock-sentinel']);
      await repo.save(record(), 'farm-one');
      await repo.save(
        record(farm: 'other', purchased: 300, bonus: 0),
        'farm-two',
      );
      expect((await repo.balance('farm')).totalPl, 1100);
      expect((await repo.balance('other')).totalPl, 300);
      final anotherAccount = StorePlRepository(
        demo: true,
        accountId: 'another',
        today: () => today,
      );
      expect((await anotherAccount.balance('farm')).totalPl, 0);
      expect(prefs.getString('aqualedger.demo.inventory.v1'), '{"sentinel":1}');
      expect(prefs.getStringList(QuickInputRepository.pondsKey), [
        'pond-sentinel',
      ]);
      expect(prefs.getStringList(SeedRepository.purchaseKey), [
        'seed-sentinel',
      ]);
      expect(prefs.getStringList(SeedRepository.stockKey), ['stock-sentinel']);
    },
  );

  test('demo owner manager worker access matches Store permissions', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', '+919000000000');
    const roleKey = 'aqualedger.demo.role.919000000000.v1';
    await prefs.setString(roleKey, 'MANAGER');
    await repo.save(record(), 'manager-add');
    await expectLater(
      repo.save(record(removing: true), 'manager-remove'),
      throwsFormatException,
    );
    await expectLater(
      repo.remove(removal(), 'manager-aggregate-remove'),
      throwsFormatException,
    );
    await prefs.setString(roleKey, 'WORKER');
    expect((await repo.balance('farm')).totalPl, 1100);
    await expectLater(repo.save(record(), 'worker-add'), throwsFormatException);
    await expectLater(
      repo.save(record(removing: true), 'worker-remove'),
      throwsFormatException,
    );
    await expectLater(
      repo.remove(removal(), 'worker-aggregate-remove'),
      throwsFormatException,
    );
    await prefs.setString(roleKey, 'OWNER');
    await repo.save(record(removing: true), 'owner-remove');
    expect((await repo.balance('farm')).totalPl, 0);
  });

  test(
    'balance JSON supports bigint strings and rejects inconsistent totals',
    () {
      final balance = StorePlBalance.fromJson({
        'purchased_pl': '2000000000',
        'bonus_pl': 100,
        'total_pl': '2000000100',
      });
      expect(balance.totalPl, 2000000100);
      expect(balance.remainingCost, '0.00');
      expect(
        StorePlBalance.fromJson({
          'purchased_pl': 2,
          'bonus_pl': 1,
          'total_pl': 3,
          'remaining_cost': '123.40',
        }).remainingCost,
        '123.40',
      );
      expect(
        () => StorePlBalance.fromJson({
          'purchased_pl': 1,
          'bonus_pl': 2,
          'total_pl': 4,
        }),
        throwsFormatException,
      );
      expect(
        () => StorePlBalance.fromJson({
          'purchased_pl': -1,
          'bonus_pl': 2,
          'total_pl': 1,
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'live RPC sends exact decimals and reads PL balances without inventory writes',
    () async {
      final paths = <String>[];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path.endsWith('save_store_pl_record')) {
            expect(
              jsonDecode(request.body),
              record(each: '0.199999').rpcParams('live'),
            );
            return http.Response(
              '"saved-id"',
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          expect(request.url.path, '/rest/v1/rpc/get_store_pl_balance');
          expect(jsonDecode(request.body), {'p_farm': 'farm'});
          return http.Response(
            '{"purchased_pl":1000,"bonus_pl":100,"total_pl":1100}',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = StorePlRepository(
        demo: false,
        client: client,
        today: () => today,
      );
      expect(await live.save(record(each: '0.199999'), 'live'), 'saved-id');
      expect((await live.balance('farm')).totalPl, 1100);
      expect(paths, hasLength(2));
    },
  );

  test(
    'live aggregate removal sends only its quantity and exact prices',
    () async {
      final value = removal(quantity: 250, each: '0.199999');
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/remove_store_pl_record');
          expect(jsonDecode(request.body), value.rpcParams('remove-live'));
          return http.Response(
            '"removed-id"',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = StorePlRepository(
        demo: false,
        client: client,
        today: () => today,
      );
      expect(await live.remove(value, 'remove-live'), 'removed-id');
    },
  );

  test('missing database RPC gives an actionable SQL update message', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient(
        (request) async => http.Response(
          '{"code":"PGRST202","message":"Missing function"}',
          404,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    addTearDown(client.dispose);
    final live = StorePlRepository(
      demo: false,
      client: client,
      today: () => today,
    );
    final needsSql = isA<FormatException>().having(
      (e) => e.message,
      'message',
      contains('latest BlueTrace SQL'),
    );
    await expectLater(live.save(record(), 'live'), throwsA(needsSql));
    await expectLater(live.remove(removal(), 'live'), throwsA(needsSql));
    await expectLater(live.balance('farm'), throwsA(needsSql));
  });

  test(
    'live permission errors are preserved for the form to display',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient(
          (request) async => http.Response(
            '{"code":"42501","message":"Not allowed"}',
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(client.dispose);
      final live = StorePlRepository(
        demo: false,
        client: client,
        today: () => today,
      );
      await expectLater(
        live.save(record(), 'live'),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', '42501'),
        ),
      );
    },
  );
}
