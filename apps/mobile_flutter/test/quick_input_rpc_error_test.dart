import 'dart:convert';

import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final boundary = PondBoundary(const [
    LatLng(16, 81),
    LatLng(16, 81.001),
    LatLng(16.001, 81.001),
    LatLng(16.001, 81),
  ]);

  (QuickInputRepository, List<http.Request>) repository() {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        requests.add(request);
        final path = request.url.path;
        if (path.contains('/rpc/')) {
          return http.Response(
            jsonEncode({
              'code': 'PGRST202',
              'message': 'Could not find the function in the schema cache',
            }),
            404,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          request.headers['accept']?.contains('application/vnd.pgrst.object') ==
                  true
              ? 'null'
              : '[]',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    return (QuickInputRepository(demo: false, client: client), requests);
  }

  test(
    'feed day loads only columns available to authenticated farmers',
    () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            request.url.path.endsWith('/pond_crop_cycles')
                ? '{"id":"current-crop"}'
                : request.url.path.endsWith('/pond_feed_day_details')
                ? 'null'
                : '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final day = await QuickInputRepository(
        demo: false,
        client: client,
      ).feedDay('pond', DateTime(2026, 10, 8));
      expect(day.rows, isEmpty);
      final feedRequest = requests.singleWhere(
        (request) => request.url.path.endsWith('/pond_feed_entries'),
      );
      expect(feedRequest.url.queryParameters['crop_id'], 'eq.current-crop');
      final columns = feedRequest.url.queryParameters['select']!;
      expect(columns, contains('inventory_product_id'));
      expect(columns, contains('feed_products(brand,product_name,stage)'));
      expect(columns, isNot(contains('unit_price_snapshot')));
      expect(columns, isNot(contains('cost_snapshot')));
    },
  );

  test(
    'feed RPC mismatch explains failure and uses current date argument',
    () async {
      final (repo, requests) = repository();
      await expectLater(
        repo.saveFeedRecord(
          pondId: 'pond-1',
          date: DateTime(2026, 10, 4),
          productId: 'feed-1',
          sessions: [1, 0, 0, 0],
          total: 1,
          feedingTime: '08:00',
          fasting: false,
          notes: '',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(contains('Feed was not saved'), contains('contact support')),
          ),
        ),
      );
      final rpc = requests.single;
      expect(rpc.url.path, endsWith('/rpc/save_daily_feed_record'));
      final params = jsonDecode(rpc.body) as Map<String, dynamic>;
      expect(params['p_feed_date'], '2026-10-04');
      expect(params.containsKey('p_feeding_date'), isFalse);
      expect(params.containsKey('P_feeding_date'), isFalse);
    },
  );

  test('Create Pond RPC mismatch explains that no pond was created', () async {
    final (repo, requests) = repository();
    await expectLater(
      repo.createPond(
        id: 'pond-1',
        farmId: 'farm-1',
        name: 'Pond Number 6',
        species: Species.vannamei,
        totalSeed: 10000,
        date: DateTime(2026, 10, 4),
        trays: 4,
        hatchery: 'Hatchery A',
        boundary: boundary,
        totalPlPriceRupees: 15000,
        transportationOtherExpensesRupees: 500,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('your pond was not created'),
        ),
      ),
    );
    expect(
      requests.any(
        (request) =>
            request.url.path.endsWith('/rpc/create_pond_with_initial_costs'),
      ),
      isTrue,
    );
  });

  test(
    'Start Cycle uses the old RPC only when no new costs need saving',
    () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/rpc/start_quick_cycle_with_costs')) {
            return http.Response(
              jsonEncode({
                'code': 'PGRST202',
                'message': 'Could not find the function in the schema cache',
              }),
              404,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            '',
            204,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = QuickInputRepository(demo: false, client: client);
      const pond = QuickPond({'id': 'pond-1'});

      await repo.startCycle(pond);
      expect(requests.map((request) => request.url.path).toList(), [
        '/rest/v1/rpc/start_quick_cycle_with_costs',
        '/rest/v1/rpc/start_quick_cycle',
      ]);

      requests.clear();
      await expectLater(
        repo.startCycle(pond, totalPlPriceRupees: 1250),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('database update'),
              contains('costs and cycle were not saved'),
            ),
          ),
        ),
      );
      expect(requests, hasLength(1));
    },
  );
}
