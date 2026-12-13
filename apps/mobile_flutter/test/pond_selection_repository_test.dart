import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_selection_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

QuickPond selectionPond({
  String id = 'pond',
  String? date = '2026-01-20',
  bool closed = false,
}) => QuickPond({
  'id': id,
  'name': 'Pond 1',
  'farm_id': 'farm',
  'farms': {'name': 'Farm'},
  'stocking_date': date,
  'purchased_pl': date == null ? 0 : 100,
  'status': closed ? 'CLOSED' : 'ACTIVE',
});
PondCycle selectionCycle(
  String id,
  String date, {
  bool closed = false,
  int? number,
}) => PondCycle.fromRow({
  'id': id,
  'stocking_date': date,
  'closed_at': closed ? '${date}T12:00:00Z' : null,
  'cycle_number': number,
});

void main() {
  test(
    'labels use current year number and physical stocking date, never crop labels or culture origin',
    () {
      final pond = QuickPond({
        ...selectionPond().data,
        'stocking_date': '2026-02-07',
        'current_crop_id': 'current',
        'culture_origin_date': '2026-01-01',
        'crop_name': 'Winter Crop 2026',
      });
      final cycles = [
        selectionCycle('old-year', '2025-01-01', closed: true, number: 8),
        selectionCycle('first', '2026-01-02', closed: true, number: 9),
        selectionCycle('current', '2026-02-07', number: 10),
      ];
      final choice = PondSelectionRepository.buildOptions(
        [pond],
        {'pond': cycles},
      ).single;
      expect(choice.label, 'Pond 1 - Cycle2 - 07/02/2026');
      expect(choice.cycleId, 'current');
      expect(choice.matches(pond), isTrue);
      expect(
        choice.matches(QuickPond({...pond.data, 'current_crop_id': 'next'})),
        isFalse,
      );
      expect(cycles.last.number, 10);
    },
  );

  test(
    'unstocked and preparation after a closed crop have no invented cycle or stocking date',
    () async {
      final ready = selectionPond(date: null);
      final preparation = QuickPond({
        ...selectionPond(id: 'closed', closed: true).data,
        'preparation_supported': true,
      });
      final choices = await PondSelectionRepository(
        demo: false,
      ).options([ready, preparation]);
      expect(
        choices.map((choice) => choice.label),
        everyElement('Pond 1 - Not started'),
      );
      expect(choices.map((choice) => choice.cycleId), everyElement(isNull));
    },
  );

  test(
    'unknown, mismatched or ambiguous running cycles never silently become Cycle1',
    () {
      for (final cycles in [
        <PondCycle>[],
        [selectionCycle('wrong-date', '2026-01-19')],
        [selectionCycle('closed', '2026-01-20', closed: true)],
        [selectionCycle('a', '2026-01-20'), selectionCycle('b', '2026-01-20')],
      ]) {
        expect(
          () => PondSelectionRepository.buildOptions(
            [selectionPond()],
            {'pond': cycles},
          ),
          throwsFormatException,
        );
      }
      expect(
        PondSelectionRepository.buildOptions([selectionPond(closed: true)], {}),
        isEmpty,
      );
    },
  );

  test(
    'live cycle loading paginates and requests only identity metadata for accessible pond IDs',
    () async {
      var calls = 0;
      final origin = DateTime(2025);
      final latest = origin.add(const Duration(days: 500));
      final date = latest.toIso8601String().substring(0, 10);
      final client = SupabaseClient(
        'https://example.invalid',
        'key',
        httpClient: MockClient((request) async {
          expect(request.url.pathSegments.last, 'pond_crop_cycles');
          expect(
            request.url.queryParameters['select'],
            'id,pond_id,stocking_date,closed_at,cycle_number',
          );
          expect(request.url.queryParameters['pond_id'], 'in.("pond")');
          final page = calls++;
          return http.Response(
            jsonEncode(
              List.generate(page == 0 ? 500 : 1, (i) {
                final index = page * 500 + i;
                final day = origin
                    .add(Duration(days: index))
                    .toIso8601String()
                    .substring(0, 10);
                return {
                  'id': 'cycle-$index',
                  'pond_id': 'pond',
                  'stocking_date': day,
                  'closed_at': index == 500 ? null : '${day}T12:00:00Z',
                  'cycle_number': index + 1,
                };
              }),
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final choice = (await PondSelectionRepository(
        demo: false,
        client: client,
      ).options([selectionPond(date: date)])).single;
      expect(calls, 2);
      expect(
        choice.cycleNumber,
        latest.difference(DateTime(latest.year)).inDays + 1,
      );
      expect(choice.cycleId, 'cycle-500');
    },
  );
}
