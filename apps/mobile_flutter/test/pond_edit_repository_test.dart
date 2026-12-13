import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_measurements.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final today = DateTime(2026, 10, 31);
Map<String, dynamic> pond(String id) => {
  'id': id,
  'farm_id': 'farm',
  'name': 'Pond $id',
  'species': 'VANNAMEI',
  'status': 'ACTIVE',
  'stocking_date': null,
  'purchased_pl': 0,
  'bonus_pl': 0,
  'check_tray_count': 0,
  'area': 1.0,
  'area_unit': 'acre',
  'area_square_meters': PondMeasurements.squareMetersPerAcre,
  'depth': 5.0,
  'depth_unit': 'feet',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StorePlRepository store;
  late QuickInputRepository quick;
  late PondEditRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode(pond('a')),
        jsonEncode(pond('b')),
      ],
    });
    store = StorePlRepository(
      demo: true,
      accountId: 'farmer',
      today: () => today,
    );
    quick = QuickInputRepository(
      demo: true,
      storePl: store,
      today: () => today,
    );
    repository = PondEditRepository(
      demo: true,
      store: store,
      today: () => today,
    );
  });

  Future<void> stock({
    String id = 'a',
    int total = 100000,
    bool fromStore = true,
  }) => quick.createCycle(
    QuickPond(pond(id)),
    requestId: 'crop-$id',
    totalSeed: total,
    stockingDate: today,
    batchMonth: today,
    trays: 4,
    hatchery: 'Coastal Hatchery',
    species: Species.vannamei,
    fromStore: fromStore,
  );

  Future<void> purchase() => store.save(
    StorePlRecord(
      farmId: 'farm',
      date: today,
      removing: false,
      purchasedPl: 80000,
      bonusPl: 20000,
      eachPrice: '0.3',
      totalPrice: '24000',
      transportationCharges: '6000',
    ),
    'purchase',
  );

  CycleEditDraft draft({
    String id = 'a',
    int total = 100000,
    int trays = 2,
    String request = 'edit',
    DateTime? date,
  }) => CycleEditDraft(
    pondId: id,
    cropId: 'crop-$id',
    requestId: request,
    totalSeed: total,
    stockingDate: date ?? today,
    batchMonth: today,
    trays: trays,
    hatchery: 'Coastal Hatchery',
    species: 'VANNAMEI',
    previousFeedKg: null,
  );

  test(
    'tray-only 4 to 2 edit preserves stocking, feed and Store valuation',
    () async {
      await purchase();
      await stock();
      final before = await repository.context('a');
      final balanceBefore = await store.balance('farm');
      final prefs = await SharedPreferences.getInstance();
      final stockingBefore = prefs.getStringList(SeedRepository.stockKey);
      await repository.updateCycle(draft());
      final after = await repository.context('a');
      final balanceAfter = await store.balance('farm');
      expect(after.cycle!['id'], before.cycle!['id']);
      expect(after.cycle!['check_tray_count'], 2);
      expect(after.pond['check_tray_count'], 2);
      for (final field in [
        'total_seed',
        'stocking_date',
        'batch_month',
        'crop_name',
        'hatchery_name',
        'species',
        'from_store',
        'previous_feed_kg',
        'previous_feed_through',
        'total_pl_price_rupees',
      ]) {
        expect(after.cycle![field], before.cycle![field], reason: field);
      }
      expect(after.totalSeed, before.totalSeed);
      expect(balanceAfter.totalPl, balanceBefore.totalPl);
      expect(balanceAfter.remainingCost, balanceBefore.remainingCost);
      expect(prefs.getStringList(SeedRepository.stockKey), stockingBefore);
    },
  );

  test(
    'decreasing a Store crop returns valued PL that another running crop can use',
    () async {
      await purchase();
      await stock();
      await stock(id: 'b', total: 1000, fromStore: false);
      expect((await store.balance('farm')).totalPl, 0);
      await repository.updateCycle(draft(total: 80000));
      final returned = await store.balance('farm');
      expect(returned.purchasedPl, 16000);
      expect(returned.bonusPl, 4000);
      expect(returned.remainingCost, '6000.00');
      await repository.updateCycle(
        draft(total: 80000),
      ); // Same request is idempotent.
      expect((await store.balance('farm')).totalPl, 20000);
      final context = await repository.context('a');
      expect(context.totalSeed, 80000);
      expect(context.cycle!['total_pl_price_rupees'], 24000);
      expect(context.pond['purchased_pl'], 64000);
      expect(context.pond['bonus_pl'], 16000);

      // An existing Store crop can use a return made by another crop.
      await quick.createPond(
        id: 'c',
        farmId: 'farm',
        name: 'Pond c',
        area: 1,
        depth: 5,
      );
      await quick.createCycle(
        QuickPond({...pond('c')}),
        requestId: 'crop-c',
        totalSeed: 10000,
        stockingDate: today,
        batchMonth: today,
        trays: 2,
        hatchery: 'Coastal Hatchery',
        species: Species.vannamei,
        fromStore: true,
      );
      await repository.updateCycle(
        draft(id: 'c', total: 20000, request: 'add-c'),
      );
      expect((await store.balance('farm')).totalPl, 0);
      expect((await repository.context('c')).totalSeed, 20000);
      expect(
        (await repository.context('c')).cycle!['total_pl_price_rupees'],
        6000,
      );
    },
  );

  test(
    'insufficient Store increase fails without changing pond, crop, seed, or balance',
    () async {
      await purchase();
      await stock();
      final prefs = await SharedPreferences.getInstance();
      final snapshots = {
        for (final key in [
          QuickInputRepository.pondsKey,
          QuickInputRepository.cyclesKey,
          SeedRepository.stockKey,
        ])
          key: prefs.getStringList(key),
      };
      await expectLater(
        repository.updateCycle(draft(total: 120000)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Only 0 PL'),
          ),
        ),
      );
      for (final entry in snapshots.entries) {
        expect(prefs.getStringList(entry.key), entry.value);
      }
      expect((await store.balance('farm')).remainingCost, '0.00');
    },
  );

  test(
    'tray changes preserve historical observations and purchased/bonus PL',
    () async {
      await purchase();
      await stock();
      final prefs = await SharedPreferences.getInstance();
      final historical = jsonEncode({
        'id': 'old-check',
        'pond_id': 'a',
        'trays': [1, 2, 3, 4],
      });
      await prefs.setStringList('aqualedger.demo.pond_tray_checks.v1', [
        historical,
      ]);
      await repository.updateCycle(draft());
      final saved = (await quick.ponds()).singleWhere((p) => p.id == 'a');
      expect(saved.trayCount, 2);
      expect(saved.data['purchased_pl'], 80000);
      expect(saved.data['bonus_pl'], 20000);
      expect(prefs.getStringList('aqualedger.demo.pond_tray_checks.v1'), [
        historical,
      ]);
      expect((await store.balance('farm')).totalPl, 0);
    },
  );

  test(
    'failed local crop write restores both pond details and returned Store balance',
    () async {
      await purchase();
      await stock();
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getStringList(QuickInputRepository.pondsKey);
      final ledgerBefore = prefs.getString(
        '${StorePlRepository.demoKey}:farmer',
      );
      await expectLater(
        store.demoEditStocking<void>(
          farm: 'farm',
          crop: 'crop-a',
          request: 'failed-edit',
          purchased: 80000,
          bonus: 20000,
          total: 80000,
          fromStore: true,
          landedCost: '30000.00',
          cycleKeys: [QuickInputRepository.pondsKey],
          save: (allocation) async {
            await prefs.setStringList(QuickInputRepository.pondsKey, []);
            throw StateError('Simulated device write failure');
          },
        ),
        throwsStateError,
      );
      expect(prefs.getStringList(QuickInputRepository.pondsKey), before);
      expect(
        prefs.getString('${StorePlRepository.demoKey}:farmer'),
        ledgerBefore,
      );
      expect((await store.balance('farm')).totalPl, 0);
    },
  );

  test('non-Store crop does not debit or credit Store', () async {
    await stock(fromStore: false);
    await repository.updateCycle(draft(total: 80000));
    expect((await repository.context('a')).totalSeed, 80000);
    expect((await store.balance('farm')).totalPl, 0);
  });

  test('reusing an edit request with changed values is rejected', () async {
    await stock(fromStore: false);
    await repository.updateCycle(draft(total: 80000));
    await expectLater(
      repository.updateCycle(draft(total: 90000)),
      throwsFormatException,
    );
    expect((await repository.context('a')).totalSeed, 80000);
  });

  test('old crop identifier cannot edit the current cycle', () async {
    await stock(fromStore: false);
    final original = draft();
    await expectLater(
      repository.updateCycle(
        CycleEditDraft(
          pondId: original.pondId,
          cropId: 'previous-crop',
          requestId: 'bad-edit',
          totalSeed: original.totalSeed,
          stockingDate: original.stockingDate,
          batchMonth: original.batchMonth,
          trays: original.trays,
          hatchery: original.hatchery,
          species: original.species,
          previousFeedKg: null,
        ),
      ),
      throwsFormatException,
    );
  });

  test(
    'manual pond edit updates converted area and clears stale geometry',
    () async {
      await repository.updatePond(
        const PondDetailsDraft(
          pondId: 'a',
          name: 'North Pond',
          area: 0.65999,
          areaUnit: 'hectare',
          depth: 1.5,
          depthUnit: 'meters',
        ),
      );
      final saved = (await quick.ponds()).singleWhere((p) => p.id == 'a');
      expect(saved.name, 'North Pond');
      expect(saved.data['area'], 0.65);
      expect(saved.data['area_square_meters'], 6500);
      expect(saved.data['depth_meters'], 1.5);
      expect(saved.data['boundary_geojson'], isNull);
      expect(saved.data['stocking_date'], isNull);
    },
  );

  test('manager and worker cannot open owner editing context', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('aqualedger.demo.account-phone.v1', '+919999999999');
    for (final role in ['MANAGER', 'WORKER']) {
      await prefs.setString('aqualedger.demo.role.919999999999.v1', role);
      await expectLater(repository.context('a'), throwsFormatException);
    }
  });

  test(
    'live edits use owner-validated atomic RPCs with the expected values',
    () async {
      final calls = <String, dynamic>{};
      final client = SupabaseClient(
        'https://example.invalid',
        'key',
        httpClient: MockClient((request) async {
          calls[request.url.path.split('/').last] = jsonDecode(request.body);
          if (request.url.path.endsWith('/get_pond_edit_context')) {
            return http.Response(
              jsonEncode({
                'pond': pond('a'),
                'cycle': null,
                'can_edit_stocking': false,
              }),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            '"crop-a"',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final live = PondEditRepository(
        demo: false,
        client: client,
        today: () => today,
      );
      await live.context('a');
      await live.updateCycle(draft());
      await live.updatePond(
        const PondDetailsDraft(
          pondId: 'a',
          name: ' Updated ',
          area: 0.345556,
          areaUnit: 'acre',
          depth: 5,
          depthUnit: 'feet',
        ),
      );
      expect(calls['get_pond_edit_context'], {'p_pond': 'a'});
      expect(calls['edit_running_pond_cycle'], draft().rpcParams());
      expect(calls['edit_pond_details']['p_area'], 0.34);
      expect(calls['edit_pond_details']['p_name'], 'Updated');
      expect(calls.length, 3);
    },
  );

  test('invalid edits fail locally before any live request', () async {
    var calls = 0;
    final client = SupabaseClient(
      'https://example.invalid',
      'key',
      httpClient: MockClient((request) async {
        calls++;
        return http.Response('null', 200);
      }),
    );
    addTearDown(client.dispose);
    final live = PondEditRepository(
      demo: false,
      client: client,
      today: () => today,
    );
    await expectLater(live.updateCycle(draft(total: 0)), throwsFormatException);
    await expectLater(
      live.updatePond(
        const PondDetailsDraft(
          pondId: 'a',
          name: 'Pond',
          area: 1,
          areaUnit: 'acre',
          depth: -1,
          depthUnit: 'feet',
        ),
      ),
      throwsFormatException,
    );
    expect(calls, 0);
  });
}
