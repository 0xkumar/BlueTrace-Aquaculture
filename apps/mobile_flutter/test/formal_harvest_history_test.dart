import 'dart:convert';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  Future<void> check({
    bool access = true,
    bool asList = false,
    bool savedBuyer = false,
  }) async {
    final seen = <http.Request>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        seen.add(request);
        final table = request.url.pathSegments.last;
        http.Response response(Object value, {int code = 200}) => http.Response(
          jsonEncode(value),
          code,
          headers: {'content-type': 'application/json'},
          request: request,
        );
        if (table == 'get_pond_financials' && !access) {
          return response({'code': '42501', 'message': 'Denied'}, code: 403);
        }
        final buyer = {'company_name': 'Coastal Buyer'};
        final deal = {
          'buyer_profiles': asList ? [buyer] : buyer,
        };
        final Object value = switch (table) {
          'ponds' => {'species': 'VANNAMEI'},
          'get_pond_financials' => [
            {
              'feed_cost': 0,
              'application_cost': 0,
              'other_expenses': 0,
              'total_expenditure': 0,
              'estimated_stock_value': 0,
            },
          ],
          'pond_crop_cycles' => [
            {'id': 'current', 'stocking_date': '2025-05-01', 'closed_at': null},
          ],
          'get_pond_cycle_history' => {
            'financials': {
              'costs_complete': true,
              'has_unpriced_harvests': false,
            },
            'harvests': savedBuyer
                ? [
                    {'id': 'formal', 'buyer_name': 'Saved Buyer'},
                  ]
                : [],
          },
          'harvests' => [
            {
              'id': 'formal',
              'harvest_date': '2025-06-01',
              'created_at': '2025-06-02T12:00:00Z',
              'status': 'COMPLETED',
              'buyer_deals': asList ? [deal] : deal,
              'harvest_finalizations': {
                'final_weight_kg': 100,
                'final_count': 40,
                if (access) ...{'final_price_per_kg': 300, 'revenue': 30000},
              },
            },
          ],
          _ => [],
        };
        return response(value);
      }),
    );
    addTearDown(client.dispose);
    final h = await SupabaseAppRepository(client).pondHistory('pond');
    expect(
      h.harvestRecords.single.buyerName,
      access ? (savedBuyer ? 'Saved Buyer' : 'Coastal Buyer') : isNull,
    );
    expect(h.harvestRecords.single.source, 'DEAL_FINALIZATION');
    final selected = seen
        .singleWhere((request) => request.url.pathSegments.last == 'harvests')
        .url
        .queryParameters['select']!;
    expect(selected.contains('buyer_deals'), access);
  }

  test(
    'formal harvest keeps the known buyer from deal relationship',
    () => check(),
  );
  test(
    'formal harvest accepts list-shaped nested relationship',
    () => check(asList: true),
  );
  test(
    'protected cycle buyer is preserved when available',
    () => check(savedBuyer: true),
  );
  test(
    'nonfinancial accounts do not receive buyer enrichment',
    () => check(access: false),
  );
}
