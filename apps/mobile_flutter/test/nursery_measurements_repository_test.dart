import 'dart:convert';

import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _day(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

final _today = DateUtils.dateOnly(DateTime.now());
final _shiftDate = _today.subtract(const Duration(days: 1));
final _stocked = _today.subtract(const Duration(days: 25));

NurseryShiftRequest _measured({
  int shrimp = 100000,
  double? kg = 250,
  double? size = 2.5,
  String? unit = 'g',
}) => NurseryShiftRequest(
  requestId: 'a7f30000-0000-4000-8000-000000000001',
  sourcePondId: 'source',
  destinationPondId: 'destination',
  shiftDate: _shiftDate,
  shiftedPl: shrimp,
  shiftedWeightKg: kg,
  shrimpSizeValue: size,
  shrimpSizeUnit: unit,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'source',
          'farm_id': 'farm',
          'name': 'Nursery A',
          'species': 'VANNAMEI',
          'status': 'ACTIVE',
          'stocking_date': _day(_stocked),
          'purchased_pl': 500000,
          'bonus_pl': 0,
          'check_tray_count': 2,
          'total_pl_price_rupees': 50000,
          'transportation_other_expenses_rupees': 5000,
        }),
        jsonEncode({
          'id': 'destination',
          'farm_id': 'farm',
          'name': 'Pond B',
          'species': 'VANNAMEI',
          'status': 'CLOSED',
          'stocking_date': _day(_stocked.subtract(const Duration(days: 60))),
          'purchased_pl': 200000,
          'closed_at': _stocked.toIso8601String(),
          'check_tray_count': 3,
        }),
      ],
      QuickInputRepository.feedKey: [
        jsonEncode({
          'pond_id': 'source',
          'feed_date': _day(_shiftDate),
          'quantity_kg': 100,
          'cost_snapshot': 10000,
          'inventory_product_id': 'store-feed',
        }),
      ],
    });
  });

  test('grams and count/kg accept equivalent rounded shrimp quantities', () {
    expect(() => _measured().validate(), returnsNormally);
    expect(
      () => _measured(size: 400, unit: 'count').validate(),
      returnsNormally,
    );
    expect(
      () => _measured(kg: 100, size: 3, shrimp: 33333).validate(),
      returnsNormally,
    );
    expect(
      () => _measured(kg: 0.001, size: 1.2345, shrimp: 1).validate(),
      returnsNormally,
    );
    expect(
      () => _measured(kg: null, size: null, unit: null).validate(),
      returnsNormally,
      reason: 'Legacy transfers remain valid without measurements.',
    );
  });

  test('partial metadata and unknown units are rejected', () {
    for (final request in [
      _measured(kg: null),
      _measured(size: null),
      _measured(unit: null),
      _measured(unit: 'kg'),
    ]) {
      expect(request.validate, throwsFormatException);
    }
  });

  test('measured shifts require an existing destination pond', () {
    final request = NurseryShiftRequest(
      requestId: 'request',
      sourcePondId: 'source',
      shiftDate: _shiftDate,
      shiftedPl: 100000,
      shiftedWeightKg: 250,
      shrimpSizeValue: 2.5,
      shrimpSizeUnit: 'g',
    );
    expect(request.validate, throwsFormatException);
  });

  test('nonfinite, zero, negative and excessive measurements are rejected', () {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
      0.0,
      -1.0,
      100000001.0,
    ]) {
      expect(_measured(kg: value).validate, throwsFormatException);
      expect(_measured(size: value).validate, throwsFormatException);
    }
  });

  test('precision and calculated-count mismatches are rejected', () {
    expect(_measured(kg: 250.0001).validate, throwsFormatException);
    expect(_measured(size: 2.50001).validate, throwsFormatException);
    expect(_measured(shrimp: 99999).validate, throwsFormatException);
    expect(
      _measured(kg: 100, size: 3, shrimp: 33334).validate,
      throwsFormatException,
    );
  });

  test(
    'demo saves preserve measurements, costs and DOC in both histories',
    () async {
      final repo = NurseryShiftingRepository(demo: true);
      final request = _measured();
      final destinationId = await repo.saveShift(request);
      for (final pondId in ['source', destinationId]) {
        final records = await repo.history(pondId);
        expect(records, hasLength(1));
        final record = records.single;
        expect(record.shiftedWeightKg, 250);
        expect(record.shrimpSizeValue, 2.5);
        expect(record.shrimpSizeUnit, 'g');
        expect(record.plShifted, 100000);
        expect(record.inheritedFeedKg, 20);
        expect(record.costCarriedRupees, 13000);
        expect(record.docOnShiftDate, 24);
        expect(record.sourcePondName, 'Nursery A');
        expect(record.destinationPondName, 'Pond B');
      }
      final prefs = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(
                prefs.getStringList(NurseryShiftingRepository.demoKey)!.single,
              )
              as Map<String, dynamic>;
      expect(saved['shifted_weight_kg'], 250);
      expect(saved['shrimp_size_value'], 2.5);
      expect(saved['shrimp_size_unit'], 'g');
    },
  );

  test(
    'retry is idempotent and changed measurements require a new request',
    () async {
      final repo = NurseryShiftingRepository(demo: true);
      final request = _measured();
      final destinationId = await repo.saveShift(request);
      expect(await repo.saveShift(request), destinationId);
      for (final changed in [
        _measured(kg: 200, size: 2),
        _measured(size: 400, unit: 'count'),
      ]) {
        await expectLater(repo.saveShift(changed), throwsFormatException);
      }
      expect(await repo.history('source'), hasLength(1));
    },
  );

  test('live preview and measured save send the exact RPC contract', () async {
    final calls = <String, Map<String, dynamic>>{};
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        final rpc = request.url.pathSegments.last;
        calls[rpc] = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        return http.Response(
          rpc == 'preview_nursery_shift'
              ? jsonEncode({'share_percent': 20, 'doc_on_shift_date': 24})
              : '"saved-destination"',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repo = NurseryShiftingRepository(demo: false, client: client);
    final request = _measured();
    expect((await repo.preview(request)).docOnShiftDate, 24);
    expect(await repo.saveShift(request), 'saved-destination');
    expect(calls.keys.toSet(), {
      'preview_nursery_shift',
      'shift_nursery_crop_with_measurements',
    });
    expect(calls['preview_nursery_shift'], {
      'p_source_pond_id': 'source',
      'p_destination_pond_id': 'destination',
      'p_shifted_pl': 100000,
      'p_shift_date': _day(_shiftDate),
    });
    expect(calls['shift_nursery_crop_with_measurements'], {
      'p_request_id': request.requestId,
      'p_source_pond_id': 'source',
      'p_destination_pond_id': 'destination',
      'p_shifted_weight_kg': 250.0,
      'p_shrimp_size_value': 2.5,
      'p_shrimp_size_unit': 'g',
      'p_shifted_pl': 100000,
      'p_shift_date': _day(_shiftDate),
    });
  });
}
