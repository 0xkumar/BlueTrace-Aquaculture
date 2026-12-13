import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/data/pond_expenses_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  PondExpensesRepository repository({
    Map<String, Object?>? finances,
    List<Map<String, Object?>> transports = const [],
    List<Map<String, Object?>> allocations = const [],
    String? deniedTable,
    String errorCode = '42501',
    List<Uri>? requests,
    bool timeout = false,
    bool paginate = false,
  }) {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        requests?.add(request.url);
        final table = request.url.pathSegments.last;
        if (timeout) return Completer<http.Response>().future;
        if (table == deniedTable) {
          return http.Response(
            jsonEncode({
              'code': errorCode,
              'message': 'Financial access denied',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        final Object value;
        switch (table) {
          case 'get_pond_cycle_financials':
            value = [
              finances ??
                  {
                    'feed_cost': 1000,
                    'application_cost': 200,
                    'other_expenses': 600,
                    'total_expenditure': 1800,
                  },
            ];
          case 'pond_crop_cycles':
            value = {'id': 'crop-current'};
          case 'manual_expenses':
            if (paginate) {
              final offset = int.parse(request.url.queryParameters['offset']!);
              value = offset == 0
                  ? List.generate(500, (_) => {'amount': 1})
                  : [
                      {'amount': 100},
                    ];
            } else {
              value = transports;
            }
          case 'pond_nursery_transfer_allocations':
            value = allocations;
          default:
            throw StateError('Unexpected table $table');
        }
        return http.Response(
          jsonEncode(value),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    return PondExpensesRepository(
      demo: false,
      client: client,
      timeout: timeout
          ? const Duration(milliseconds: 10)
          : const Duration(seconds: 2),
    );
  }

  test(
    'expense totals equal recorded costs with no automatic allowance',
    () async {
      final requests = <Uri>[];
      final result = await repository(
        requests: requests,
        transports: [
          {'amount': 100},
        ],
      ).load('pond-a');
      expect(result.feedCostRupees, 1000);
      expect(result.transportationCostRupees, 100);
      expect(result.applicationsCostRupees, 200);
      expect(result.otherRecordedCostRupees, 500);
      expect(result.otherExpensesRupees, 500);
      expect(result.totalExpensesRupees, 1800);
      expect(
        result.feedCostRupees +
            result.transportationCostRupees +
            result.applicationsCostRupees +
            result.otherExpensesRupees,
        result.totalExpensesRupees,
      );
      expect(requests.first.pathSegments.last, 'get_pond_cycle_financials');
      final manualQuery = requests.singleWhere(
        (url) => url.pathSegments.last == 'manual_expenses',
      );
      expect(manualQuery.queryParameters['category'], 'ilike.%transport%');
      expect(manualQuery.queryParameters['pond_id'], 'eq.pond-a');
      expect(
        requests.any((url) => url.pathSegments.last == 'count_samples'),
        isFalse,
      );
      expect(
        requests.any(
          (url) => url.pathSegments.last == 'reference_shrimp_prices',
        ),
        isFalse,
      );
    },
  );

  test(
    'transport matches RPC incoming and outgoing allocations including older crops',
    () async {
      final result = await repository(
        transports: [
          {'amount': 100},
        ],
        allocations: [
          {
            'source_crop_id': 'another-crop',
            'destination_crop_id': 'crop-current',
            'source_pond_id': 'other',
            'destination_pond_id': 'pond-a',
            'transport_cost_rupees': 70,
          },
          {
            'source_crop_id': 'crop-current',
            'destination_crop_id': 'other-crop',
            'source_pond_id': 'pond-a',
            'destination_pond_id': 'other',
            'transport_cost_rupees': 20,
          },
          {
            'source_crop_id': 'crop-previous',
            'destination_crop_id': 'other-crop',
            'source_pond_id': 'other',
            'destination_pond_id': 'pond-a',
            'transport_cost_rupees': 50,
          },
        ],
      ).load('pond-a');
      expect(result.transportationCostRupees, 200);
      expect(result.otherRecordedCostRupees, 400);
      expect(result.totalExpensesRupees, 1800);
    },
  );

  test('all transport ledger pages are included', () async {
    final result = await repository(paginate: true).load('pond-a');
    expect(result.transportationCostRupees, 600);
    expect(result.otherRecordedCostRupees, 0);
  });

  test('permission failure stops all further financial reads', () async {
    final requests = <Uri>[];
    await expectLater(
      repository(
        deniedTable: 'get_pond_cycle_financials',
        requests: requests,
      ).load('pond-a'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    expect(requests, hasLength(1));
  });

  test(
    'ledger failure is an error instead of a zero transport amount',
    () async {
      await expectLater(
        repository(deniedTable: 'manual_expenses').load('pond-a'),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('missing, invalid or inconsistent RPC totals are rejected', () async {
    for (final finances in <Map<String, Object?>>[
      {'feed_cost': 1, 'application_cost': 2, 'other_expenses': 3},
      {
        'feed_cost': 'NaN',
        'application_cost': 2,
        'other_expenses': 3,
        'total_expenditure': 6,
      },
      {
        'feed_cost': 1,
        'application_cost': 2,
        'other_expenses': 3,
        'total_expenditure': 8,
      },
      {
        'feed_cost': -1,
        'application_cost': 2,
        'other_expenses': 3,
        'total_expenditure': 4,
      },
    ]) {
      await expectLater(
        repository(finances: finances).load('pond-a'),
        throwsFormatException,
      );
    }
  });

  test('timeout provides a retry message instead of loading forever', () async {
    await expectLater(
      repository(timeout: true).load('pond-a'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('too long'),
        ),
      ),
    );
  });

  test(
    'missing database function has a clear migration mismatch message',
    () async {
      await expectLater(
        repository(
          deniedTable: 'get_pond_cycle_financials',
          errorCode: 'PGRST202',
        ).load('pond-a'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('out of sync'),
          ),
        ),
      );
    },
  );

  test(
    'demo expense split preserves source and shifted pond balances',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'source',
            'name': 'Source',
            'stocking_date': '2026-09-01',
            'total_pl_price_rupees': 500,
            'transportation_other_expenses_rupees': 100,
          }),
          jsonEncode({
            'id': 'destination',
            'name': 'Destination',
            'stocking_date': '2026-10-01',
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'source',
            'feed_date': '2026-09-30',
            'session_number': 1,
            'quantity_kg': 10,
            'inventory_product_id': 'store-feed',
            'cost_snapshot': 300,
          }),
        ],
        'aqualedger.demo.applications.v1': [
          jsonEncode({
            'pond_id': 'source',
            'application_date': '2026-09-30',
            'display_name': 'Minerals',
            'inventory_product_id': 'store-minerals',
            'quantity': 1,
            'unit': 'kg',
            'amount': 100,
          }),
        ],
        NurseryShiftingRepository.demoKey: [
          jsonEncode({
            'source_pond_id': 'source',
            'destination_pond_id': 'destination',
            'shift_date': '2026-10-01',
            'inherited_feed_kg': 5,
            'share_percent': 50,
            'crop_started_on': '2026-09-01',
            'feed_cost_rupees': 150,
            'pl_cost_rupees': 250,
            'transport_cost_rupees': 50,
            'application_cost_rupees': 50,
            'other_cost_rupees': 0,
          }),
          // An earlier destination crop and unrelated transfers are not part of
          // the demo history's current crop totals.
          jsonEncode({
            'source_pond_id': 'older',
            'destination_pond_id': 'destination',
            'shift_date': '2026-08-01',
            'inherited_feed_kg': 1,
            'transport_cost_rupees': 20,
          }),
          jsonEncode({
            'source_pond_id': 'other-a',
            'destination_pond_id': 'other-b',
            'shift_date': '2026-10-01',
          }),
        ],
      });
      final demo = PondExpensesRepository(demo: true);
      final source = await demo.load('source');
      final destination = await demo.load('destination');
      for (final result in [source, destination]) {
        expect(result.feedCostRupees, 150);
        expect(result.transportationCostRupees, 50);
        expect(result.applicationsCostRupees, 50);
        expect(result.otherRecordedCostRupees, 250);
        expect(result.recordedTotalRupees, 500);
        expect(result.totalExpensesRupees, 500);
      }
      expect(
        source.recordedTotalRupees + destination.recordedTotalRupees,
        1000,
      );
    },
  );
}
