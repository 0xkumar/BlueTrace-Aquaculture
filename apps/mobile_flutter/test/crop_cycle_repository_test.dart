import 'dart:convert';

import 'package:aqualedger_mobile/core/data/crop_groups_repository.dart';
import 'package:aqualedger_mobile/core/data/local_crops_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _day = DateTime(2026, 11, 11);
const _pond = QuickPond({
  'id': 'pond',
  'farm_id': 'farm',
  'name': 'Pond',
  'status': 'ACTIVE',
  'stocking_date': null,
});
Future<void> _save(QuickInputRepository repo, String name) => repo.createCycle(
  _pond,
  requestId: 'cycle',
  totalSeed: 100,
  stockingDate: _day,
  batchMonth: DateTime(2026, 11),
  trays: 4,
  hatchery: 'Hatchery',
  species: Species.vannamei,
  fromStore: false,
  cropName: name,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'demo save, exact retry and expiry preserve the historical crop name',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(_pond.data),
      ]);
      var now = DateTime(2026, 11, 11);
      final local = LocalCropsRepository(accountId: 'owner', now: () => now);
      await local.add('Coastal Crop');
      final repo = QuickInputRepository(demo: true, today: () => _day);
      await _save(repo, 'Coastal Crop');
      await _save(repo, 'Coastal Crop');
      await expectLater(_save(repo, 'Changed Crop'), throwsFormatException);
      now = DateTime(2027, 5, 11);
      expect(await local.entries(), isEmpty);
      final cycles = await PondOverviewRepository(demo: true).cycles('pond');
      expect(cycles.single.cropName, 'Coastal Crop');
      expect(prefs.getStringList(QuickInputRepository.cyclesKey), hasLength(1));
    },
  );

  test(
    'live named cycle uses atomic crop RPC with normalized crop name',
    () async {
      String? endpoint;
      Map<String, dynamic>? payload;
      final client = SupabaseClient(
        'https://example.invalid',
        'key',
        httpClient: MockClient((request) async {
          endpoint = request.url.pathSegments.last;
          payload = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode('cycle'),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      await _save(
        QuickInputRepository(demo: false, client: client, today: () => _day),
        '  Winter  Crop 2026  ',
      );
      expect(endpoint, 'start_pond_crop');
      expect(payload!['p_crop_name'], 'Winter Crop 2026');
      expect(payload!['p_from_store'], false);
      expect(payload!['p_request_id'], 'cycle');
    },
  );

  test(
    'live crop browser paginates so groups include more than one API page',
    () async {
      var calls = 0;
      final client = SupabaseClient(
        'https://example.invalid',
        'key',
        httpClient: MockClient((request) async {
          final page = calls++;
          expect(
            request.url.queryParameters['select'],
            contains('pond_seed_stockings'),
          );
          return http.Response(
            jsonEncode(
              List.generate(
                page == 0 ? 500 : 1,
                (index) => {
                  'id': '${page * 500 + index}',
                  'pond_id': 'pond',
                  'stocking_date': '2026-01-01',
                  'crop_name': 'Summer Crop 2026',
                  'pond_seed_stockings': [
                    {'purchased_pl': 100, 'bonus_pl': 20},
                  ],
                },
              ),
            ),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final groups = await CropGroupsRepository(demo: false, client: client)
          .groups([
            const PondSummary(
              id: 'pond',
              name: 'Pond',
              species: Species.vannamei,
              doc: 0,
              todayFeedKg: 0,
              latestCount: null,
              countAgeDays: null,
              estimatedBiomassKg: null,
              status: DataStatus.good,
            ),
          ]);
      expect(calls, 2);
      expect(groups.single.cycles, hasLength(501));
      expect(groups.single.cycles.first.cycle.totalSeed, 120);
    },
  );
}
