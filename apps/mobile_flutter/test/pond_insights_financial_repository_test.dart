import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final requests = <String>[];
  SupabaseAppRepository repository({
    bool oldServer = false,
    bool denied = false,
    double? transportation = 10000,
  }) {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        requests.add(request.url.path.split('/').last);
        final operational = request.url.path.endsWith(
          'get_pond_operational_metrics',
        );
        final newFinancials = request.url.path.endsWith(
          'get_pond_insight_financials',
        );
        final code = !operational && denied
            ? '42501'
            : newFinancials && oldServer
            ? 'PGRST202'
            : null;
        return http.Response(
          jsonEncode(
            code == null
                ? [
                    operational
                        ? {
                            'estimated_biomass_kg': 2000,
                            'calculation_payload_json': {
                              'average_body_weight_g': 19,
                            },
                          }
                        : {
                            'feed_cost': 352000,
                            'application_cost': 48000,
                            'pl_cost': newFinancials ? 100000 : null,
                            'other_expenses': newFinancials ? 20000 : 120000,
                            'transportation_cost': transportation,
                            'total_expenditure': 520000,
                            'estimated_stock_value': 640000,
                            'valuation_count': newFinancials ? 40 : null,
                            'valuation_price_per_kg': newFinancials
                                ? 320
                                : null,
                          },
                  ]
                : {'code': code, 'message': 'Unavailable'},
          ),
          code == null ? 200 : 403,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    return SupabaseAppRepository(client);
  }

  setUp(requests.clear);
  test(
    'New financial endpoint maps separate PL cost and exact valuation basis',
    () async {
      final data = await repository().pondInsights('pond');
      expect(data.plCost, 100000);
      expect(data.otherExpenses, 20000);
      expect(data.transportationCost, 10000);
      expect(data.plAndTransportationCost, 110000);
      expect(data.otherExpensesExcludingTransportation, 10000);
      expect(
        data.feedCost! +
            data.applicationCost! +
            data.plAndTransportationCost! +
            data.otherExpensesExcludingTransportation!,
        data.totalExpenditure,
      );
      expect(data.totalExpenditure, 520000);
      expect(data.valuationCount, 40);
      expect(data.valuationPricePerKg, 320);
      expect(data.estimatedStockValue, 640000);
      expect(data.averageBodyWeightG, 19);
      expect(requests, [
        'get_pond_operational_metrics',
        'get_pond_insight_financials',
      ]);
    },
  );
  test(
    'Older servers retain published totals without mislabelling the combined expense',
    () async {
      final data = await repository(oldServer: true).pondInsights('pond');
      expect(data.totalExpenditure, 520000);
      expect(data.estimatedStockValue, 640000);
      expect(data.plCost, isNull);
      expect(data.otherExpenses, isNull);
      expect(data.valuationCount, isNull);
      expect(data.valuationPricePerKg, isNull);
      expect(data.plAndTransportationCost, isNull);
      expect(data.otherExpensesExcludingTransportation, isNull);
      expect(requests.last, 'get_pond_cycle_financials');
    },
  );
  test(
    'Financial denial does not make another request to bypass permissions',
    () async {
      final data = await repository(denied: true).pondInsights('pond');
      expect(data.estimatedBiomassKg, 2000);
      expect(data.plCost, isNull);
      expect(data.estimatedStockValue, isNull);
      expect(requests, [
        'get_pond_operational_metrics',
        'get_pond_insight_financials',
      ]);
    },
  );
  test('A recorded zero transportation cost is valid', () async {
    final data = await repository(transportation: 0).pondInsights('pond');
    expect(data.plAndTransportationCost, 100000);
    expect(data.otherExpensesExcludingTransportation, 20000);
  });
  test('Unknown transportation does not produce a misleading split', () async {
    final data = await repository(transportation: null).pondInsights('pond');
    expect(data.plAndTransportationCost, isNull);
    expect(data.otherExpensesExcludingTransportation, isNull);
    expect(data.totalExpenditure, 520000);
  });
}
