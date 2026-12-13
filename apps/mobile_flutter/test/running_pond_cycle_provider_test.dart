import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/running_pond_cycle_provider.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'running archive is selected by crop ID even when old and new crops share a stocking day',
    () async {
      final old = PondCycle.fromRow({
        'id': 'old',
        'stocking_date': '2026-10-01',
        'closed_at': '2026-10-02',
      });
      final current = PondCycle.fromRow({
        'id': 'current',
        'stocking_date': '2026-10-01',
      });
      final keys = <PondCycleKey>[];
      final currentArchive = PondCycleArchive(
        cycle: current,
        history: const PondHistory(
          feedEntries: [],
          applications: [],
          counts: [],
        ),
      );
      final container = ProviderContainer.test(
        overrides: [
          pondCyclesProvider(
            'pond',
          ).overrideWith((ref) async => [old, current]),
          pondCycleHistoryProvider.overrideWith((ref, key) async {
            keys.add(key);
            return key.cycleId == 'current'
                ? currentArchive
                : throw StateError('Old crop must not be loaded');
          }),
        ],
      );
      expect(
        await container.read(runningPondCycleProvider('pond').future),
        same(currentArchive),
      );
      expect(keys, [(pondId: 'pond', cycleId: 'current')]);
    },
  );

  test(
    'only closed crops returns no running cycle without fetching an archive',
    () async {
      final container = ProviderContainer.test(
        overrides: [
          pondCyclesProvider('pond').overrideWith(
            (ref) async => [
              PondCycle.fromRow({
                'id': 'old',
                'stocking_date': '2026-01-01',
                'closed_at': '2026-04-01',
              }),
            ],
          ),
          pondCycleHistoryProvider.overrideWith(
            (ref, key) async => throw StateError('Must not load old records'),
          ),
        ],
      );
      expect(
        await container.read(runningPondCycleProvider('pond').future),
        isNull,
      );
    },
  );

  test(
    'archive load failure is surfaced instead of falling back to old data',
    () async {
      final container = ProviderContainer.test(
        overrides: [
          pondCyclesProvider('pond').overrideWith(
            (ref) async => [
              PondCycle.fromRow({
                'id': 'current',
                'stocking_date': '2026-10-01',
              }),
            ],
          ),
          pondCycleHistoryProvider.overrideWith(
            (ref, key) async => throw const FormatException('Unavailable'),
          ),
        ],
      );
      await expectLater(
        container.read(runningPondCycleProvider('pond').future),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'valuation fetches references for the cycle count without querying pond-wide money or history',
    () async {
      final tables = <String>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          final table = request.url.pathSegments.last;
          tables.add(table);
          Object result;
          switch (table) {
            case 'ponds':
              expect(request.url.queryParameters['id'], 'eq.pond');
              result = {'species': 'VANNAMEI'};
            case 'current_reference_shrimp_prices':
              expect(
                request.url.queryParameters['market_location'],
                'eq.India',
              );
              expect(request.url.queryParameters['count_value'], 'lte.200');
              result = [
                {
                  'count_value': 60,
                  'price_per_kg': 300,
                  'price_date': '2026-10-01',
                  'market_location': 'India',
                },
              ];
            case 'feed_rules':
              result = [
                {
                  'feed_percent': 2.58,
                  'min_abw_g': 16,
                  'max_abw_g': 18,
                  'effective_from': '2025-01-01',
                  'effective_to': null,
                  'version': 1,
                },
              ];
            default:
              throw StateError('Pond-wide query is forbidden: $table');
          }
          return http.Response(
            jsonEncode(result),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final result = await SupabaseAppRepository(
        client,
      ).pondCycleValuation('pond', 60);
      expect(result.feedPercent, 2.58);
      expect(result.prices, {60: 300});
      expect(tables.toSet(), {
        'ponds',
        'current_reference_shrimp_prices',
        'feed_rules',
      });
      await client.dispose();
    },
  );
}
