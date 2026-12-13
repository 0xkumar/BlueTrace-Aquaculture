import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/farmer_dashboard_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, Object?> priceRow(
  int id, {
  double count = 50,
  double price = 320,
  String species = 'VANNAMEI',
  String market = 'India',
}) => {
  'id': 'price-$id',
  'species': species,
  'count_value': count,
  'price_per_kg': price,
  'market_location': market,
  // The current view can publish prices saved on an earlier day indefinitely.
  'price_date': '2026-09-01',
  'created_at': '2026-09-01T08:00:00Z',
};

SupabaseClient clientWith(
  Future<http.Response> Function(http.Request) respond,
) {
  final client = SupabaseClient(
    'https://example.invalid',
    'test-key',
    httpClient: MockClient(respond),
  );
  addTearDown(client.dispose);
  return client;
}

http.Response jsonResponse(
  http.Request request,
  Object body, {
  int status = 200,
}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
  request: request,
);

void main() {
  test(
    'saved prices from an earlier day remain available without a day filter',
    () async {
      final requests = <Uri>[];
      final client = clientWith((request) async {
        requests.add(request.url);
        expect(
          request.url.pathSegments.last,
          'current_reference_shrimp_prices',
        );
        return jsonResponse(request, [
          priceRow(1, count: 30, price: 430),
          priceRow(2, market: 'Nellore', price: 315.5),
          priceRow(3, species: 'TIGER', count: 20, price: 780),
          priceRow(4, count: 250, price: 150),
        ]);
      });

      final rows = await FarmerDashboardRepository(
        demo: false,
        client: client,
      ).todayPrices();

      expect(rows, hasLength(2));
      expect(rows.first.species, Species.vannamei);
      expect(rows.first.count, 30);
      expect(rows.first.pricePerKg, 430);
      expect(rows.last.species, Species.tiger);
      expect(
        rows.every((row) => row.market == 'India' && row.count <= 200),
        isTrue,
      );
      expect(requests.single.queryParameters, isNot(contains('price_date')));
      expect(requests.single.queryParameters['market_location'], 'eq.India');
      expect(requests.single.queryParameters['count_value'], 'lte.200');
    },
  );

  test(
    'a refreshed saved list replaces prices and removes deleted counts',
    () async {
      var saved = [priceRow(1, count: 30, price: 430), priceRow(2)];
      final client = clientWith((request) async {
        expect(
          request.url.pathSegments.last,
          'current_reference_shrimp_prices',
        );
        return jsonResponse(request, saved);
      });
      final repository = FarmerDashboardRepository(demo: false, client: client);

      final original = await repository.todayPrices();
      expect(original.map((row) => row.count), [30, 50]);

      saved = [priceRow(3, price: 350)];
      final updated = await repository.todayPrices();
      expect(updated.map((row) => row.count), [50]);
      expect(updated.single.pricePerKg, 350);

      saved = [];
      expect(await repository.todayPrices(), isEmpty);
    },
  );

  test('all pages of the current saved list are loaded', () async {
    final offsets = <int>[];
    final client = clientWith((request) async {
      expect(request.url.pathSegments.last, 'current_reference_shrimp_prices');
      expect(request.url.queryParameters, isNot(contains('price_date')));
      expect(request.url.queryParameters['market_location'], 'eq.India');
      expect(request.url.queryParameters['count_value'], 'lte.200');
      expect(request.url.queryParameters['limit'], '500');
      final offset = int.parse(request.url.queryParameters['offset']!);
      offsets.add(offset);
      return jsonResponse(
        request,
        offset == 0
            ? List.generate(500, (i) => priceRow(i, count: (i + 1) / 10))
            : [priceRow(500, count: 50.1, price: 900)],
      );
    });

    final rows = await FarmerDashboardRepository(
      demo: false,
      client: client,
    ).todayPrices();

    expect(offsets, [0, 500]);
    expect(rows, hasLength(501));
    expect(rows.last.count, 50.1);
    expect(rows.last.pricePerKg, 900);
  });

  test(
    'a failed later page surfaces the error instead of a partial price list',
    () async {
      final client = clientWith((request) async {
        final offset = int.parse(request.url.queryParameters['offset']!);
        return offset == 0
            ? jsonResponse(request, List.generate(500, (i) => priceRow(i)))
            : jsonResponse(request, {
                'code': '42501',
                'message': 'Price access denied',
              }, status: 403);
      });

      await expectLater(
        FarmerDashboardRepository(demo: false, client: client).todayPrices(),
        throwsA(
          isA<PostgrestException>().having(
            (error) => error.code,
            'code',
            '42501',
          ),
        ),
      );
    },
  );

  test(
    'cycle valuation uses the same saved list and replaces removed counts',
    () async {
      var saved = [
        priceRow(1, count: 30, price: 430),
        priceRow(2),
        priceRow(3, price: 999, market: 'Nellore'),
        priceRow(4, count: 201, price: 150),
      ];
      final priceRequests = <Uri>[];
      final client = clientWith((request) async {
        switch (request.url.pathSegments.last) {
          case 'ponds':
            return jsonResponse(request, {'species': 'VANNAMEI'});
          case 'current_reference_shrimp_prices':
            priceRequests.add(request.url);
            return jsonResponse(request, saved);
          case 'feed_rules':
            return jsonResponse(request, []);
          default:
            throw StateError('Unexpected request: ${request.url.path}');
        }
      });
      final repository = SupabaseAppRepository(client);

      expect((await repository.pondCycleValuation('pond', 50)).prices, {
        30: 430,
        50: 320,
      });
      saved = [priceRow(3, price: 350)];
      expect((await repository.pondCycleValuation('pond', 50)).prices, {
        50: 350,
      });
      saved = [];
      expect((await repository.pondCycleValuation('pond', 50)).prices, isEmpty);
      expect(priceRequests, hasLength(3));
      for (final request in priceRequests) {
        expect(request.queryParameters['species'], 'eq.VANNAMEI');
        expect(request.queryParameters['market_location'], 'eq.India');
        expect(request.queryParameters['count_value'], 'lte.200');
        expect(request.queryParameters, isNot(contains('price_date')));
      }
    },
  );
}
