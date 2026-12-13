import 'dart:async';
import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseAppRepository _repository({
  required List<http.Request> seen,
  bool financialAccess = true,
  bool missingDetailRpc = false,
  bool hangDetailRpc = false,
  bool includeApplications = false,
  bool detailWithoutFeeds = false,
  bool oldApplicationColumns = false,
  bool emptyOperationalFeeds = false,
  bool legacyOutsidePrices = false,
  Map<String, Object?>? detailFinancials = const {
    'costs_complete': true,
    'has_unpriced_harvests': false,
  },
  Duration financialTimeout = const Duration(seconds: 8),
}) {
  final client = SupabaseClient(
    'https://example.invalid',
    'test-key',
    httpClient: MockClient((request) async {
      seen.add(request);
      final table = request.url.pathSegments.last;
      http.Response response(Object data, {int status = 200}) => http.Response(
        jsonEncode(data),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );
      if (table == 'get_pond_financials' && !financialAccess) {
        return response({
          'code': '42501',
          'message': 'Financial access not granted',
        }, status: 403);
      }
      if (table == 'get_pond_cycle_history') {
        if (hangDetailRpc) return Completer<http.Response>().future;
        if (missingDetailRpc) {
          return response({
            'code': 'PGRST202',
            'message': 'Could not find the function in the schema cache',
          }, status: 404);
        }
        return response({
          'cycle': {
            'id': 'current-crop',
            'pond_id': 'pond-a',
            'previous_feed_kg': 50,
          },
          'financials': ?detailFinancials,
          // Deliberately reverse the operational order. Matching by date or
          // session would associate the wrong product's recorded price.
          if (!detailWithoutFeeds)
            'feeds': [
              {
                'id': 'feed-beta',
                'unit_price_snapshot': 80,
                'cost_snapshot': 400,
              },
              {
                'id': 'feed-alpha',
                'unit_price_snapshot': 60,
                'cost_snapshot': 180,
              },
              {
                'id': 'not-in-operational-history',
                'unit_price_snapshot': 999,
                'cost_snapshot': 9999,
              },
            ],
          if (includeApplications)
            'applications': [
              {'id': 'mineral', 'category_snapshot': 'Minerals'},
              {'id': 'probiotic', 'category_snapshot': 'Probiotics'},
              {'id': 'supplement', 'category_snapshot': 'Supplements'},
              {'id': 'chemical', 'category_snapshot': 'Chemicals'},
              // A deliberately unknown historical category stays unknown even
              // if an unrelated/current category appears in the same payload.
              {
                'id': 'unknown',
                'category_snapshot': null,
                'category': 'Probiotics',
              },
            ],
        });
      }
      if (table == 'pond_application_entries' &&
          oldApplicationColumns &&
          request.url.queryParameters['select']!.contains('product_type')) {
        return response({
          'code': 'PGRST204',
          'message': 'Unknown product_type',
        }, status: 400);
      }
      final Object rows = switch (table) {
        'ponds' => {'species': 'VANNAMEI'},
        'get_pond_financials' => [
          {
            'feed_cost': 580,
            'application_cost': 0,
            'other_expenses': 0,
            'total_expenditure': 580,
            'estimated_stock_value': 0,
          },
        ],
        'pond_crop_cycles' => [
          {
            'id': 'current-crop',
            'stocking_date': '2026-09-01',
            'closed_at': null,
          },
          {
            'id': 'old-crop',
            'stocking_date': '2026-06-01',
            'closed_at': '2026-08-01T13:00:00Z',
          },
        ],
        'pond_application_entries' =>
          includeApplications
              ? [
                  for (final id in [
                    'probiotic',
                    'mineral',
                    'supplement',
                    'chemical',
                    'unknown',
                  ])
                    {
                      'id': id,
                      'inventory_product_id': legacyOutsidePrices
                          ? null
                          : 'store-$id',
                      'application_date': '2026-09-03T00:00:00Z',
                      'display_name_snapshot': id,
                      'quantity': 2,
                      'unit': 'kg',
                      if (financialAccess) 'amount': 100,
                    },
                ]
              : <Map<String, Object?>>[],
        'pond_feed_entries' =>
          emptyOperationalFeeds
              ? <Map<String, Object?>>[]
              : [
                  {
                    'id': 'feed-alpha',
                    'inventory_product_id': legacyOutsidePrices
                        ? null
                        : 'store-alpha',
                    'feed_date': '2026-09-03',
                    'session_number': 1,
                    'session_label': 'Morning',
                    'quantity_kg': 3,
                    'feed_products': {
                      'brand': 'Brand',
                      'product_name': 'Alpha',
                    },
                  },
                  {
                    'id': 'feed-beta',
                    'inventory_product_id': 'store-beta',
                    'feed_date': '2026-09-03',
                    'session_number': 1,
                    'session_label': 'Morning',
                    'quantity_kg': 5,
                    'feed_products': {'brand': 'Brand', 'product_name': 'Beta'},
                  },
                  {
                    'id': 'feed-unpriced',
                    'feed_date': '2026-09-02',
                    'session_number': 1,
                    'quantity_kg': 2,
                    'feed_products': null,
                  },
                  {
                    'id': 'feed-old',
                    'feed_date': '2026-07-03',
                    'session_number': 1,
                    'quantity_kg': 10,
                    'feed_products': {'brand': 'Old', 'product_name': 'Feed'},
                  },
                ],
        _ => <Map<String, Object?>>[],
      };
      return response(rows);
    }),
  );
  addTearDown(client.dispose);
  return SupabaseAppRepository(
    client,
    historyFinancialTimeout: financialTimeout,
  );
}

void main() {
  test(
    'legacy outside prices stay unknown in live feed and treatment history',
    () async {
      final history = await _repository(
        seen: [],
        includeApplications: true,
        legacyOutsidePrices: true,
      ).pondHistory('pond-a');
      expect(history.feedEntries.first.quantityKg, 3);
      expect(history.feedEntries.first.unitPriceRupees, isNull);
      expect(history.feedEntries.first.costRupees, isNull);
      expect(history.feedEntries[1].costRupees, 400);
      expect(history.applications, hasLength(5));
      expect(
        history.applications.every((entry) => entry.amount == null),
        isTrue,
      );
    },
  );
  test(
    'owner feed costs match saved entry IDs across same-day products',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(seen: seen).pondHistory('pond-a');
      final feeds = history.feedEntries;
      expect(feeds, hasLength(4));
      expect(feeds[0].productName, 'Brand Alpha');
      expect(feeds[0].quantityKg, 3);
      expect(feeds[0].unitPriceRupees, 60);
      expect(feeds[0].costRupees, 180);
      expect(feeds[1].productName, 'Brand Beta');
      expect(feeds[1].quantityKg, 5);
      expect(feeds[1].unitPriceRupees, 80);
      expect(feeds[1].costRupees, 400);
      expect(feeds[2].unitPriceRupees, isNull);
      expect(feeds[2].costRupees, isNull);
      expect(feeds[3].date, DateTime(2026, 7, 3));
      expect(feeds[3].costRupees, isNull);
      expect(history.financials?.totalFeedCostRupees, 580);
      final detail = seen.singleWhere(
        (request) => request.url.pathSegments.last == 'get_pond_cycle_history',
      );
      expect(jsonDecode(detail.body), {
        'p_pond': 'pond-a',
        'p_crop': 'current-crop',
      });
      final operational = seen.singleWhere(
        (request) => request.url.pathSegments.last == 'pond_feed_entries',
      );
      final columns = operational.url.queryParameters['select']!.split(',');
      expect(columns, contains('id'));
      expect(columns, isNot(contains('cost_snapshot')));
      expect(columns, isNot(contains('unit_price_snapshot')));
    },
  );

  test(
    'nonfinancial account never requests or exposes private feed costs',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        financialAccess: false,
      ).pondHistory('pond-a');
      expect(history.feedEntries, hasLength(4));
      expect(history.financials, isNull);
      expect(history.financialError, isNull);
      for (final feed in history.feedEntries) {
        expect(feed.costRupees, isNull);
        expect(feed.unitPriceRupees, isNull);
      }
      final tables = seen
          .map((request) => request.url.pathSegments.last)
          .toSet();
      expect(tables, isNot(contains('get_pond_cycle_history')));
      expect(tables, isNot(contains('manual_expenses')));
      expect(tables, isNot(contains('pond_nursery_transfer_allocations')));
      final operational = seen.singleWhere(
        (request) => request.url.pathSegments.last == 'pond_feed_entries',
      );
      expect(
        operational.url.queryParameters['select'],
        isNot(contains('cost_snapshot')),
      );
      expect(
        operational.url.queryParameters['select'],
        isNot(contains('unit_price_snapshot')),
      );
    },
  );

  test(
    'missing detail RPC retains operational feeds and known totals',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        missingDetailRpc: true,
      ).pondHistory('pond-a');
      expect(history.feedEntries.map((row) => row.quantityKg), [3, 5, 2, 10]);
      expect(history.feedEntries.map((row) => row.productName), [
        'Brand Alpha',
        'Brand Beta',
        null,
        'Old Feed',
      ]);
      expect(
        history.feedEntries.every((row) => row.costRupees == null),
        isTrue,
      );
      expect(history.financials?.totalFeedCostRupees, 580);
      expect(history.financialError, isNull);
    },
  );

  test(
    'slow detail RPC cannot hide operational feeds or known totals',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        hangDetailRpc: true,
        financialTimeout: const Duration(milliseconds: 20),
      ).pondHistory('pond-a').timeout(const Duration(seconds: 1));
      expect(history.feedEntries.map((row) => row.quantityKg), [3, 5, 2, 10]);
      expect(
        history.feedEntries.every((row) => row.costRupees == null),
        isTrue,
      );
      expect(history.financials?.totalFeedCostRupees, 580);
      expect(history.financialError, isNull);
      expect(
        seen.where(
          (request) =>
              request.url.pathSegments.last == 'get_pond_cycle_history',
        ),
        hasLength(1),
      );
    },
  );
  test(
    'current application categories use saved snapshots by ID without a feeds payload',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        includeApplications: true,
        detailWithoutFeeds: true,
      ).pondHistory('pond-a');
      expect(history.applications.map((row) => row.name), [
        'Probiotic',
        'Mineral',
        'Supplement',
        'Chemical',
        'Unknown',
      ]);
      expect(history.applications.map((row) => row.category), [
        'Probiotics',
        'Minerals',
        'Supplements',
        'Chemicals',
        null,
      ]);
      final operational = seen.singleWhere(
        (request) =>
            request.url.pathSegments.last == 'pond_application_entries',
      );
      expect(
        operational.url.queryParameters['select']!.split(','),
        contains('id'),
      );
    },
  );

  test(
    'missing detail RPC retains applications with unknown historical categories',
    () async {
      final history = await _repository(
        seen: [],
        includeApplications: true,
        missingDetailRpc: true,
      ).pondHistory('pond-a');
      expect(history.applications, hasLength(5));
      expect(history.applications.every((row) => row.category == null), isTrue);
      expect(history.applications.map((row) => row.amount), everyElement(100));
    },
  );

  test(
    'older application column fallback still retains IDs for saved categories',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        includeApplications: true,
        detailWithoutFeeds: true,
        oldApplicationColumns: true,
      ).pondHistory('pond-a');
      expect(history.applications.map((row) => row.category), [
        'Probiotics',
        'Minerals',
        'Supplements',
        'Chemicals',
        null,
      ]);
      final queries = seen
          .where(
            (request) =>
                request.url.pathSegments.last == 'pond_application_entries',
          )
          .toList();
      expect(queries, hasLength(2));
      for (final query in queries) {
        expect(query.url.queryParameters['select']!.split(','), contains('id'));
      }
    },
  );

  test(
    'nonfinancial applications remain visible without requesting category/price detail RPC',
    () async {
      final seen = <http.Request>[];
      final history = await _repository(
        seen: seen,
        financialAccess: false,
        includeApplications: true,
      ).pondHistory('pond-a');
      expect(history.applications, hasLength(5));
      expect(history.applications.every((row) => row.amount == null), isTrue);
      expect(history.applications.every((row) => row.category == null), isTrue);
      expect(
        seen.where(
          (request) =>
              request.url.pathSegments.last == 'get_pond_cycle_history',
        ),
        isEmpty,
      );
    },
  );
  test(
    'opening feed without a saved price keeps current costs incomplete even without feed rows',
    () async {
      final history = await _repository(
        seen: [],
        emptyOperationalFeeds: true,
        detailFinancials: {
          'costs_complete': false,
          'has_unpriced_harvests': false,
        },
      ).pondHistory('pond-a');
      expect(history.feedEntries, isEmpty);
      expect(history.financials?.costsComplete, isFalse);
      expect(history.financials?.revenueComplete, isTrue);
    },
  );

  test(
    'current detail completeness retains missing harvest revenue and unknown RPC metadata',
    () async {
      final unpriced = await _repository(
        seen: [],
        detailFinancials: {
          'costs_complete': true,
          'has_unpriced_harvests': true,
        },
      ).pondHistory('pond-a');
      expect(unpriced.financials?.costsComplete, isTrue);
      expect(unpriced.financials?.revenueComplete, isFalse);
      for (final missing in [false, true]) {
        final history = await _repository(
          seen: [],
          missingDetailRpc: missing,
          detailFinancials: null,
        ).pondHistory('pond-a');
        expect(history.financials?.costsComplete, isFalse);
        expect(history.financials?.revenueComplete, isFalse);
      }
    },
  );
}
