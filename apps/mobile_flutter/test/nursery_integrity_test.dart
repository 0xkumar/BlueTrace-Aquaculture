import 'dart:convert';

import 'package:aqualedger_mobile/core/data/demo_nursery_commit.dart';
import 'package:aqualedger_mobile/core/data/demo_store_transfers.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailPondWrite extends InMemorySharedPreferencesStore {
  _FailPondWrite(super.data) : super.withData();
  bool fail = true;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (fail && key == 'flutter.${QuickInputRepository.pondsKey}') {
      fail = false;
      return false;
    }
    return super.setValue(type, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final stocked = DateTime.now()
      .subtract(const Duration(days: 25))
      .toIso8601String()
      .substring(0, 10);
  NurseryShiftRequest request({
    String id = 'request',
    String destination = 'b',
    int amount = 100000,
  }) => NurseryShiftRequest(
    requestId: id,
    sourcePondId: 'a',
    destinationPondId: destination,
    shiftDate: DateTime.parse(today),
    shiftedPl: amount,
    shiftedWeightKg: amount / 1000,
    shrimpSizeValue: 1,
    shrimpSizeUnit: 'g',
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'a',
          'farm_id': 'farm',
          'name': 'Nursery',
          'status': 'ACTIVE',
          'stocking_date': stocked,
          'purchased_pl': 500000,
          'bonus_pl': 0,
          'current_crop_id': 'crop-a',
          'check_tray_count': 3,
          'area_square_meters': 4000,
          'total_pl_price_rupees': 1000,
          'transportation_other_expenses_rupees': 200,
        }),
        jsonEncode({
          'id': 'b',
          'farm_id': 'farm',
          'name': 'Destination',
          'status': 'CLOSED',
          'purchased_pl': 50000,
          'stocking_date': '2026-01-01',
          'check_tray_count': 2,
          'closed_at': '2026-02-01T00:00:00Z',
          'area_square_meters': 4000,
          'pin_latitude': 16.0,
          'map_boundary_geojson': {'type': 'Polygon'},
        }),
      ],
    });
  });

  test(
    'existing destination retains identity, map, and its old crop',
    () async {
      final repo = NurseryShiftingRepository(demo: true);
      expect(await repo.saveShift(request()), 'b');
      final ponds = await QuickInputRepository(demo: true).ponds();
      expect(ponds, hasLength(2));
      final destination = ponds.singleWhere((p) => p.id == 'b');
      expect(destination.data['pin_latitude'], 16.0);
      expect(destination.data['map_boundary_geojson'], isNotNull);
      expect(destination.data['current_crop_id'], 'request');
      final cycles = await PondOverviewRepository(demo: true).cycles('b');
      expect(cycles, hasLength(2));
      expect(cycles.where((c) => c.isRunning).single.id, 'request');
      expect(await repo.saveShift(request()), 'b');
      expect(await repo.history('b'), hasLength(1));
    },
  );

  test('opening feed is included once and follows the source crop', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(QuickInputRepository.cyclesKey, [
      jsonEncode({
        'id': 'crop-a',
        'pond_id': 'a',
        'stocking_date': stocked,
        'previous_feed_kg': 1000,
        'previous_feed_through': DateTime.now()
            .subtract(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10),
      }),
    ]);
    await prefs.setStringList(QuickInputRepository.feedKey, [
      jsonEncode({'pond_id': 'a', 'feed_date': today, 'quantity_kg': 100}),
      jsonEncode({'pond_id': 'a', 'feed_date': stocked, 'quantity_kg': 500}),
    ]);
    final repo = NurseryShiftingRepository(demo: true);
    expect((await repo.preview(request())).inheritedFeedKg, 220);
    await repo.saveShift(request());
    expect((await repo.history('b')).single.inheritedFeedKg, 220);
  });

  test(
    'rounded-zero percentage has the requested error and boundary stays valid',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final ponds = prefs
          .getStringList(QuickInputRepository.pondsKey)!
          .map((raw) => jsonDecode(raw) as Map<String, dynamic>)
          .toList();
      ponds.first['purchased_pl'] = 1000000000;
      await prefs.setStringList(
        QuickInputRepository.pondsKey,
        ponds.map(jsonEncode).toList(),
      );
      final repo = NurseryShiftingRepository(demo: true);
      await expectLater(
        repo.preview(request(amount: 1)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Transfer Quantity is Too small',
          ),
        ),
      );
      expect(
        (await repo.preview(request(amount: 5))).sharePercent,
        greaterThan(0),
      );
    },
  );

  test(
    'failed pond write is recovered after reload with no duplicate transfer',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final stored = <String, Object>{
        for (final key in prefs.getKeys()) 'flutter.$key': prefs.get(key)!,
      };
      SharedPreferencesStorePlatform.instance = _FailPondWrite(stored);
      final repo = NurseryShiftingRepository(demo: true);
      await expectLater(repo.saveShift(request()), throwsFormatException);
      await prefs.reload();
      expect(prefs.getString(DemoNurseryCommit.pendingKey), isNotNull);
      expect(await repo.saveShift(request()), 'b');
      expect(prefs.getString(DemoNurseryCommit.pendingKey), isNull);
      expect(await QuickInputRepository(demo: true).ponds(), hasLength(2));
      expect(await repo.history('a'), hasLength(1));
      expect(
        await PondOverviewRepository(demo: true).cycles('b'),
        hasLength(2),
      );
    },
  );

  test('parallel saves of the same request commit once', () async {
    final repo = NurseryShiftingRepository(demo: true);
    expect(
      await Future.wait([repo.saveShift(request()), repo.saveShift(request())]),
      ['b', 'b'],
    );
    expect(await repo.history('a'), hasLength(1));
  });

  for (final oldCrop in ['old-crop-a', null]) {
    test(
      'unknown historical crop $oldCrop never inherits a later crop\'s prices',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(NurseryShiftingRepository.demoKey, [
          jsonEncode({
            'id': 'old-transfer',
            'source_pond_id': 'a',
            'source_crop_id': oldCrop,
            'destination_pond_id': 'b',
            'destination_crop_id': 'old-crop-b',
            'source_original_stocked_pl': 500000,
            'pl_shifted': 100000,
            'crop_started_on': '2026-01-01',
            // Even a same-day replacement crop cannot identify the old source.
            'shift_date': today,
            'pl_cost_rupees': 11,
            'transport_cost_rupees': 7,
            'other_cost_rupees': 9,
            'inherited_feed_kg': 200,
          }),
        ]);
        final oldTransfer = demoStoreTransfers(prefs).single;
        expect(oldTransfer['pl_cost_rupees'], 11);
        expect(oldTransfer['transport_cost_rupees'], 7);
        expect(oldTransfer['other_cost_rupees'], 9);
        expect(oldTransfer['inherited_feed_kg'], 200);
        expect(oldTransfer['cost_carried_rupees'], 27);
      },
    );
  }

  test('expense changes propagate through demo transfer descendants', () async {
    final prefs = await SharedPreferences.getInstance();
    final repo = NurseryShiftingRepository(demo: true);
    await prefs.setStringList('aqualedger.demo.daily_other_expenses.v1', [
      jsonEncode({
        'id': 'expense',
        'pond_id': 'a',
        'crop_id': 'crop-a',
        'expense_date': today,
        'amount': 100,
      }),
    ]);
    await repo.saveShift(request());
    final transfer = demoStoreTransfers(prefs).single;
    final child = <String, dynamic>{
      'id': 'child',
      'source_pond_id': 'b',
      'source_crop_id': 'request',
      'destination_pond_id': 'c',
      'destination_crop_id': 'crop-c',
      'source_original_stocked_pl': 100000,
      'pl_shifted': 50000,
      'shift_date': today,
      'integrity_version': 2,
    };
    await prefs.setStringList(NurseryShiftingRepository.demoKey, [
      jsonEncode(transfer),
      jsonEncode(child),
    ]);
    await prefs.setStringList('aqualedger.demo.daily_other_expenses.v1', [
      jsonEncode({
        'id': 'expense',
        'pond_id': 'a',
        'crop_id': 'crop-a',
        'expense_date': today,
        'amount': 200,
      }),
    ]);
    final recalculated = demoStoreTransfers(prefs);
    expect(recalculated.first['other_cost_rupees'], 40);
    expect(recalculated.last['other_cost_rupees'], 20);
    await prefs.setStringList('aqualedger.demo.daily_other_expenses.v1', []);
    expect(
      demoStoreTransfers(prefs).every((r) => r['other_cost_rupees'] == 0),
      isTrue,
    );
  });
}
