import 'dart:convert';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondInsightsProvider;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'Reopening insights reads changed published value instead of retaining cached financials',
    () async {
      var currentValue = 80000.0;
      var loads = 0;
      final provider = pondInsightsProvider('pond');
      final container = ProviderContainer(
        overrides: [
          provider.overrideWith((ref) async {
            loads++;
            return PondInsightsData(
              calculatedAt: DateTime(2026, 10, 13),
              averageDailyFeedKg: null,
              estimatedBiomassKg: 250,
              estimatedPopulation: null,
              averageBodyWeightG: null,
              feedPercent: null,
              feedWindowDays: null,
              estimatedSurvivalPercent: null,
              dailyGrowthG: null,
              weeklyGrowthG: null,
              fcr: null,
              feedCost: null,
              applicationCost: null,
              otherExpenses: null,
              totalExpenditure: null,
              estimatedStockValue: currentValue,
              ruleVersion: null,
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      final first = container.listen(provider, (_, _) {});
      expect(
        (await container.read(provider.future)).estimatedStockValue,
        80000,
      );
      first.close();
      await container.pump();
      currentValue = 100000;
      final second = container.listen(provider, (_, _) {});
      expect(
        (await container.read(provider.future)).estimatedStockValue,
        100000,
      );
      expect(loads, 2);
      second.close();
    },
  );
  SupabaseAppRepository repository({
    bool denyPond = false,
    String financialCode = '42501',
  }) {
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        final operational = request.url.path.endsWith(
          'get_pond_operational_metrics',
        );
        if (operational && !denyPond) {
          return http.Response(
            jsonEncode([
              {'estimated_biomass_kg': 250.0},
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          jsonEncode({
            'code': operational ? '42501' : financialCode,
            'message': operational
                ? 'Pond access not granted'
                : 'Financial access not granted',
          }),
          403,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    return SupabaseAppRepository(client);
  }

  test(
    'assigned staff see operational insights without financial permission',
    () async {
      final result = await repository().pondInsights('assigned-pond');
      expect(result.estimatedBiomassKg, 250);
      expect(result.feedCost, isNull);
      expect(result.totalExpenditure, isNull);
    },
  );
  test('another owners pond remains denied', () async {
    await expectLater(
      repository(denyPond: true).pondInsights('foreign-pond'),
      throwsA(isA<PostgrestException>()),
    );
  });
  test(
    'unexpected database failures are not hidden as missing financial grants',
    () async {
      await expectLater(
        repository(financialCode: 'XX000').pondInsights('assigned-pond'),
        throwsA(isA<PostgrestException>()),
      );
    },
  );
}
