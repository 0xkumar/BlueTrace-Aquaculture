import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  SupabaseAppRepository repository({
    required bool sampleInLatestCrop,
    String? errorTable,
    String? errorCode,
    bool denyFinancials = false,
    bool hangFinancials = false,
    Duration? financialTimeout,
    List<Uri>? seenQueries,
    double currentCount = 50,
    List<Map<String, Object?>> additionalPrices = const [],
    List<Map<String, Object?>> manualExpenses = const [],
    List<Map<String, Object?>>? cropCycles,
  }) {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        seenQueries?.add(request.url);
        final table = request.url.pathSegments.last;
        if (table == 'get_pond_financials' && hangFinancials) {
          return Completer<http.Response>().future;
        }
        // The real schema grants operational feed columns but not per-entry
        // price columns to authenticated users.
        if (table == 'pond_feed_entries' &&
            (request.url.queryParameters['select'] ?? '').contains(
              'cost_snapshot',
            )) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'permission denied for column cost_snapshot',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (table == 'get_pond_financials' && denyFinancials) {
          return http.Response(
            jsonEncode({
              'code': '42501',
              'message': 'Financial access not granted',
            }),
            403,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (table == errorTable && errorCode != null) {
          return http.Response(
            jsonEncode({
              'code': errorCode,
              'message': 'Could not load $table from the schema cache',
            }),
            404,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        Object rows = <Map<String, Object?>>[];
        switch (table) {
          case 'ponds':
            rows = {'species': 'VANNAMEI'};
          case 'get_pond_financials':
            rows = [
              {
                'feed_cost': 0,
                'application_cost': 0,
                'other_expenses': 0,
                'total_expenditure': 0,
                'estimated_stock_value': 0,
              },
            ];
          case 'pond_crop_cycles':
            rows =
                cropCycles ??
                [
                  {
                    'id': 'new-crop',
                    'stocking_date': '2026-09-01',
                    'closed_at': null,
                  },
                  {
                    'id': 'old-crop',
                    'stocking_date': '2026-06-01',
                    'closed_at': '2026-08-01T13:00:00Z',
                  },
                ];
          case 'manual_expenses':
            rows = manualExpenses;
          case 'count_samples':
            rows = [
              {
                'sample_date': '2026-07-05',
                'count_value': 100,
                'average_body_weight_g': 10,
                'sample_weight': null,
                'sample_quantity': null,
                'notes': null,
              },
              if (sampleInLatestCrop)
                {
                  'sample_date': '2026-09-03',
                  'count_value': currentCount,
                  'average_body_weight_g': 20,
                  'sample_weight': null,
                  'sample_quantity': null,
                  'notes': null,
                },
            ];
          case 'current_reference_shrimp_prices':
            expect(request.url.queryParameters['market_location'], 'eq.India');
            expect(request.url.queryParameters['count_value'], 'lte.200');
            rows = [
              ...additionalPrices,
              {
                'id': 'bad-price',
                'count_value': 50,
                'price_per_kg': 'NaN',
                'price_date': '2026-09-03',
                'market_location': null,
                'created_at': '2026-09-03T10:00:00Z',
              },
              {
                'id': 'valid-price',
                'count_value': 50,
                'price_per_kg': 380,
                'price_date': '2026-09-02',
                'market_location': 'India',
                'created_at': '2026-09-02T10:00:00Z',
              },
            ];
          case 'feed_rules':
            rows = [
              {
                'feed_percent': 'NaN',
                'min_abw_g': 19,
                'max_abw_g': 21,
                'effective_from': '2026-01-01T00:00:00Z',
                'effective_to': null,
                'version': 2,
              },
              {
                'feed_percent': 4,
                'min_abw_g': 19,
                'max_abw_g': 21,
                'effective_from': '2026-01-01T00:00:00Z',
                'effective_to': null,
                'version': 1,
              },
            ];
        }
        return http.Response(
          jsonEncode(rows),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    return SupabaseAppRepository(
      client,
      historyFinancialTimeout: financialTimeout ?? const Duration(seconds: 8),
    );
  }

  test(
    'current PL expenses exclude prior crops while preserving full history',
    () async {
      final seen = <Uri>[];
      final history = await repository(
        sampleInLatestCrop: true,
        seenQueries: seen,
        manualExpenses: [
          {
            'crop_id': 'new-crop',
            'expense_date': '2026-09-01',
            'category': 'PL purchase',
            'amount': 38000,
          },
          // Date overlap must not transfer a cost from another crop.
          {
            'crop_id': 'old-crop',
            'expense_date': '2026-09-01',
            'category': 'PL purchase',
            'amount': 40000,
          },
          {
            'crop_id': null,
            'expense_date': '2026-08-20',
            'category': 'Transportation',
            'amount': 900,
          },
          {
            'crop_id': 'new-crop',
            'expense_date': '2026-09-02',
            'category': 'Labour',
            'amount': 500,
          },
          {
            'crop_id': 'old-crop',
            'expense_date': '2026-09-02',
            'category': 'Labour',
            'amount': 700,
          },
        ],
      ).pondHistory('pond-1');
      expect(history.financials?.seedAndTransportRupees, 38000);
      expect(history.financials?.otherManualExpensesRupees, 500);
      expect(history.financials?.expenses, hasLength(5));
      expect(history.financials?.expenses.map((row) => row.amountRupees), [
        38000,
        40000,
        900,
        500,
        700,
      ]);
      final query = seen.singleWhere(
        (url) => url.pathSegments.last == 'manual_expenses',
      );
      expect(query.queryParameters['select'], anyOf(equals('*'), contains('crop_id')));
    },
  );

  test(
    'first crop includes setup expenses and caps costs at India closing day',
    () async {
      final history = await repository(
        sampleInLatestCrop: true,
        cropCycles: [
          {
            'id': 'new-crop',
            'stocking_date': '2026-09-01',
            'closed_at': '2026-10-20T19:00:00Z',
          },
        ],
        manualExpenses: [
          {
            'crop_id': null,
            'expense_date': '2026-08-20',
            'category': 'PL purchase',
            'amount': 1200,
          },
          {
            'crop_id': null,
            'expense_date': '2026-10-21',
            'category': 'Transportation',
            'amount': 50,
          },
          {
            'crop_id': null,
            'expense_date': '2026-10-22',
            'category': 'Labour',
            'amount': 90,
          },
        ],
      ).pondHistory('pond-1');
      expect(history.financials?.seedAndTransportRupees, 1250);
      expect(history.financials?.otherManualExpensesRupees, 0);
      expect(history.financials?.expenses, hasLength(3));
    },
  );

  test('Reduced intermediate count uses its lower anchor metadata', () async {
    final history = await repository(
      sampleInLatestCrop: true,
      currentCount: 62,
      additionalPrices: [
        {
          'id': 'rate-60',
          'count_value': 60,
          'price_per_kg': 360,
          'price_date': '2026-10-12',
          'market_location': 'India',
          'created_at': '2026-10-12T10:00:00Z',
        },
        {
          'id': 'rate-70',
          'count_value': 70,
          'price_per_kg': 340,
          'price_date': '2026-10-13',
          'market_location': 'India',
          'created_at': '2026-10-13T10:00:00Z',
        },
      ],
    ).pondHistory('pond-1');
    expect(history.financials?.priceMarket, 'India');
    expect(history.financials?.priceAsOf, DateTime(2026, 10, 12));
    expect(history.financials?.countPrices[70], 340);
  });

  test(
    'old crop samples remain in history but cannot price the new crop',
    () async {
      final history = await repository(
        sampleInLatestCrop: false,
      ).pondHistory('pond-1');
      expect(history.counts, hasLength(1));
      expect(history.currentCropStartDate, DateTime(2026, 9, 1));
      expect(history.financials?.approvedFeedPercent, isNull);
      expect(history.financials?.priceAsOf, isNull);
      expect(history.financials?.countPrices, {50.0: 380.0});
    },
  );

  test(
    'staff without finance grant receive records without money queries',
    () async {
      final seen = <Uri>[];
      final history = await repository(
        sampleInLatestCrop: true,
        denyFinancials: true,
        seenQueries: seen,
      ).pondHistory('pond-1');
      expect(history.counts, hasLength(2));
      expect(history.financials, isNull);
      expect(history.financialError, isNull);
      final tables = seen.map((url) => url.pathSegments.last).toSet();
      expect(tables, isNot(contains('manual_expenses')));
      expect(tables, isNot(contains('reference_shrimp_prices')));
      expect(tables, isNot(contains('current_reference_shrimp_prices')));
      expect(tables, isNot(contains('feed_rules')));
      final feedQuery = seen.singleWhere(
        (url) => url.pathSegments.last == 'pond_feed_entries',
      );
      expect(
        feedQuery.queryParameters['select'],
        isNot(contains('cost_snapshot')),
      );
      final treatmentQuery = seen.singleWhere(
        (url) => url.pathSegments.last == 'pond_application_entries',
      );
      expect(
        treatmentQuery.queryParameters['select'],
        isNot(contains('amount')),
      );
      final harvestQuery = seen.singleWhere(
        (url) => url.pathSegments.last == 'pond_harvest_records',
      );
      expect(
        harvestQuery.queryParameters['select'],
        isNot(contains('total_price')),
      );
    },
  );

  test('financial totals load without restricted feed price columns', () async {
    final seen = <Uri>[];
    final history = await repository(
      sampleInLatestCrop: true,
      seenQueries: seen,
    ).pondHistory('pond-1');
    expect(history.financials?.totalFeedCostRupees, 0);
    final feedQuery = seen.singleWhere(
      (url) => url.pathSegments.last == 'pond_feed_entries',
    );
    expect(
      feedQuery.queryParameters['select'],
      isNot(contains('cost_snapshot')),
    );
    expect(
      feedQuery.queryParameters['select'],
      isNot(contains('unit_price_snapshot')),
    );
  });

  test('sample history loads without the retired benchmark schema', () async {
    final seen = <Uri>[];
    final history = await repository(
      sampleInLatestCrop: true,
      errorTable: 'pond_growth_observations',
      errorCode: 'XX000',
      seenQueries: seen,
    ).pondHistory('pond-1');

    expect(history.counts.map((sample) => sample.count), [100, 50]);
    expect(history.counts.map((sample) => sample.averageBodyWeightG), [10, 20]);
    expect(history.unavailableSections, isNot(contains('Growth observations')));
    final tables = seen.map((url) => url.pathSegments.last).toSet();
    expect(tables, isNot(contains('pond_growth_observations')));
    expect(tables, isNot(contains('growth_benchmarks')));
    expect(tables, isNot(contains('growth_benchmark_days')));
  });

  test('slow financial RPC does not block operational history', () async {
    final history = await repository(
      sampleInLatestCrop: true,
      hangFinancials: true,
      financialTimeout: const Duration(milliseconds: 20),
    ).pondHistory('pond-1');
    expect(history.counts, hasLength(2));
    expect(history.financials, isNull);
    expect(history.financialError, contains('too long'));
  });

  test(
    'missing optional history table leaves other records available',
    () async {
      final history = await repository(
        sampleInLatestCrop: true,
        errorTable: 'pond_vibrio_reports',
        errorCode: 'PGRST205',
      ).pondHistory('pond-1');
      expect(history.counts, hasLength(2));
      expect(history.vibrioReports, isEmpty);
      expect(history.unavailableSections, contains('Vibrio reports'));
    },
  );

  test('missing core feed table gives a clear database update error', () async {
    await expectLater(
      repository(
        sampleInLatestCrop: true,
        errorTable: 'pond_feed_entries',
        errorCode: 'PGRST205',
      ).pondHistory('pond-1'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('app and database are out of sync'),
        ),
      ),
    );
  });

  test(
    'unexpected database failures still surface as database errors',
    () async {
      await expectLater(
        repository(
          sampleInLatestCrop: true,
          errorTable: 'pond_vibrio_reports',
          errorCode: 'XX000',
        ).pondHistory('pond-1'),
        throwsA(isA<PostgrestException>()),
      );
    },
  );

  test(
    'valid current sample uses valid rule and price amid malformed rows',
    () async {
      final history = await repository(
        sampleInLatestCrop: true,
      ).pondHistory('pond-1');
      expect(history.counts, hasLength(2));
      expect(history.financials?.approvedFeedPercent, 4);
      expect(history.financials?.priceAsOf, DateTime(2026, 9, 2));
      expect(history.financials?.priceMarket, 'India');
      expect(history.financials?.countPrices, {50.0: 380.0});
    },
  );
}
