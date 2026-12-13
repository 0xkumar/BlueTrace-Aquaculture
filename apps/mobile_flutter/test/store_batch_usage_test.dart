import 'dart:convert';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_usage.dart';
import 'package:aqualedger_mobile/features/farmer/store_batch_usage_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> cycle(
  String id,
  String pond,
  String start,
  String? batch, {
  String? closed,
  num expense = 100,
  num revenue = 200,
}) => {
  'id': id,
  'pond_id': pond,
  'pond_name': 'Pond $pond',
  'stocking_date': start,
  'batch_month': batch,
  'closed_at': closed,
  'total_cost': expense,
  'revenue': revenue,
};

StoreCropReport detail(String id, double quantity) => StoreCropReport({
  'crop_id': id,
  'pond_name': 'Pond A',
  'stocking_date': '2026-05-01',
  'end_date': '2026-06-30',
  'expenses': {'PL': 25},
  'transfers': {},
  'rows': [
    {
      'activity_date': '2026-05-02',
      'name': 'Avanti Feed 1',
      'source': 'Feed',
      'category': 'Feed',
      'brand': 'Avanti',
      'feed_number': 1,
      'unit': 'kg',
      'quantity': quantity,
      'cost': quantity * 10,
    },
  ],
});

void main() {
  test(
    '10 original cycles retain different lengths while 5 restarts form another batch',
    () {
      final rows = <Map<String, dynamic>>[
        for (var i = 1; i <= 10; i++)
          cycle(
            'old-$i',
            '$i',
            '2026-05-01',
            '2026-05-01',
            closed: i <= 5 ? '2026-07-01' : '2026-09-01',
            revenue: i == 1 ? 0 : 200,
          ),
        for (var i = 1; i <= 5; i++)
          cycle(
            'new-$i',
            '$i',
            '2026-07-02',
            '2026-07-01',
            closed: '2026-09-01',
            expense: 300,
            revenue: 400,
          ),
      ];
      final batches = StoreUsageBatch.group(rows.reversed.toList());
      expect(batches.map((b) => b.key), ['2026-07', '2026-05']);
      expect(batches.last.cycles, hasLength(10));
      expect(batches.last.expenses, 1000);
      expect(batches.last.revenue, 1800);
      expect(batches.last.profit, 800);
      expect(batches.last.closed, 10);
      expect(batches.first.cycles, hasLength(5));
      expect(batches.first.expenses, 1500);
      expect(batches.first.revenue, 2000);
      expect(batches.first.profit, 500);
    },
  );

  test(
    'selected batch groups across stocking months and keeps years separate',
    () {
      final batches = StoreUsageBatch.group([
        cycle('a', 'A', '2024-02-29', '2024-02-01'),
        cycle('b', 'B', '2024-03-01', '2024-02-01'),
        cycle('c', 'C', '2025-02-01', '2025-02-01'),
        cycle('legacy', 'D', '2024-01-01', null),
      ]);
      expect(batches.map((b) => b.key), ['2025-02', '2024-02', 'unassigned']);
      expect(batches[1].cycles, hasLength(2));
      expect(storeBatchName(batches[1]), 'February 2024');
      expect(storeBatchName(batches.last), 'Batch not set');
      expect(batches[1].running, 2);
    },
  );

  test(
    'known amounts round to rupees and missing-price warnings survive grouping',
    () {
      final batch = StoreUsageBatch.group([
        {
          ...cycle(
            'a',
            'A',
            '2026-05-01',
            '2026-05-01',
            expense: .1,
            revenue: .2,
          ),
          'has_unpriced': true,
        },
        {
          ...cycle(
            'b',
            'B',
            '2026-05-01',
            '2026-05-01',
            expense: .2,
            revenue: .4,
          ),
          'has_unpriced_harvest': true,
          'has_overlapping_harvests': true,
        },
      ]).single;
      expect(batch.expenses, .3);
      expect(batch.revenue, .6);
      expect(batch.profit, .3);
      expect(batch.hasUnpriced, isTrue);
      expect(batch.hasUnpricedHarvest, isTrue);
      expect(batch.hasOverlappingHarvests, isTrue);
      expect(
        () => StoreUsageBatch.group([
          {
            ...cycle('bad', 'A', '2026-05-01', '2026-05-01'),
            'total_cost': double.nan,
          },
        ]),
        throwsFormatException,
      );
    },
  );

  test(
    'batch economics stay farm scoped and final harvest dates exclude partial harvests',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          if (request.url.path == '/rest/v1/pond_harvest_records') {
            expect(
              request.url.queryParameters['crop_id'],
              'in.("old","missing-final")',
            );
            expect(request.url.queryParameters['is_partial'], 'eq.false');
            expect(
              request.url.queryParameters['select'],
              'id,crop_id,harvest_date,is_partial',
            );
            return http.Response(
              jsonEncode([
                {
                  'id': 'full',
                  'crop_id': 'old',
                  'harvest_date': '2026-06-28',
                  'is_partial': false,
                },
                {
                  'id': 'partial',
                  'crop_id': 'old',
                  'harvest_date': '2026-06-30',
                  'is_partial': true,
                },
                {
                  'id': 'foreign',
                  'crop_id': 'other-farm',
                  'harvest_date': '2026-06-29',
                  'is_partial': false,
                },
                {
                  'id': 'older',
                  'crop_id': 'old',
                  'harvest_date': '2026-06-27',
                  'is_partial': false,
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          expect(request.url.path, '/rest/v1/rpc/get_store_batch_usage');
          expect(jsonDecode(request.body), {'p_farm': 'farm-A'});
          return http.Response(
            jsonEncode([
              cycle(
                'old',
                'A',
                '2026-05-01',
                '2026-05-01',
                closed: '2026-07-01',
              ),
              cycle(
                'missing-final',
                'B',
                '2026-05-01',
                '2026-05-01',
                closed: '2026-07-01',
              ),
              cycle('new', 'A', '2026-07-02', '2026-07-01'),
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final rows = await InventoryRepository(
        demo: false,
        client: client,
      ).batchUsage('farm-A');
      expect(StoreUsageBatch.group(rows), hasLength(2));
      expect(rows.first['final_harvest_date'], '2026-06-28');
      expect(rows[1]['final_harvest_date'], isNull);
      expect(rows.last['final_harvest_date'], isNull);
      expect(rows.first['closed_at'], '2026-07-01');
    },
  );

  test(
    'missing backend RPC gives actionable error rather than fake zero economics',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({'code': 'PGRST202', 'message': 'Missing function'}),
            404,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(client.dispose);
      await expectLater(
        InventoryRepository(demo: false, client: client).batchUsage('farm'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('database update'),
          ),
        ),
      );
    },
  );

  test(
    'demo batches preserve old costs and revenues after restart and isolate farms',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'A',
            'name': 'Pond A',
            'farm_id': 'farm',
            'status': 'ACTIVE',
            'stocking_date': '2026-07-01',
            'purchased_pl': 10000,
            'bonus_pl': 0,
            'batch_month': '2026-07-01',
          }),
          jsonEncode({
            'id': 'B',
            'name': 'Other farm pond',
            'farm_id': 'other',
            'status': 'ACTIVE',
            'stocking_date': '2026-05-01',
            'purchased_pl': 10000,
            'bonus_pl': 0,
            'batch_month': '2026-05-01',
          }),
        ],
        QuickInputRepository.cyclesKey: [
          jsonEncode({
            'id': 'old',
            'pond_id': 'A',
            'stocking_date': '2026-05-01',
            'batch_month': '2026-05-01',
            'closed_at': '2026-06-30T00:00:00Z',
            'total_pl_price_rupees': 100,
          }),
          jsonEncode({
            'id': 'new',
            'pond_id': 'A',
            'stocking_date': '2026-07-01',
            'batch_month': '2026-07-01',
            'total_pl_price_rupees': 300,
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'A',
            'feed_date': '2026-05-02',
            'quantity_kg': 10,
            'cost_snapshot': 50,
            'inventory_product_id': 'store-feed',
            'feed_product_id': 'feed',
            'feed_products': {'brand': 'Avanti', 'product_name': 'Feed 1'},
          }),
          jsonEncode({
            'pond_id': 'A',
            'feed_date': '2026-07-02',
            'quantity_kg': 20,
            'cost_snapshot': 200,
            'inventory_product_id': 'store-feed',
            'feed_product_id': 'feed',
            'feed_products': {'brand': 'Avanti', 'product_name': 'Feed 1'},
          }),
        ],
        'aqualedger.demo.pond_harvest_records.v1': [
          jsonEncode({
            'pond_id': 'A',
            'harvest_date': '2026-06-28',
            'is_partial': false,
            'total_price': 250,
          }),
          jsonEncode({
            'pond_id': 'A',
            'harvest_date': '2026-06-29',
            'is_partial': true,
            'total_price': 50,
          }),
          jsonEncode({
            'pond_id': 'A',
            'harvest_date': '2026-07-03',
            'is_partial': true,
            'total_price': 700,
          }),
          jsonEncode({
            'pond_id': 'B',
            'harvest_date': '2026-06-30',
            'total_price': 9999,
          }),
        ],
      });
      final repo = InventoryRepository(demo: true);
      final batches = StoreUsageBatch.group(await repo.batchUsage('farm'));
      expect(batches, hasLength(2));
      expect(batches.last.expenses, 150);
      expect(batches.last.revenue, 300);
      expect(batches.last.profit, 150);
      expect(batches.last.cycles.single['final_harvest_date'], '2026-06-28');
      expect(batches.first.cycles.single['final_harvest_date'], isNull);
      expect(batches.first.expenses, 500);
      expect(batches.first.revenue, 700);
      expect(batches.first.profit, 200);
      expect(
        await repo.cropReport(batches.last.cycles.single['id']),
        isA<StoreCropReport>().having((r) => r.total, 'total', 150),
      );
    },
  );
}
