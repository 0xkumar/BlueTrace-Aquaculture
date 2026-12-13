import 'dart:convert';
import 'dart:io';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> archiveFixture() => {
  'cycle': {
    'id': 'old',
    'pond_id': 'pond-a',
    'cycle_number': 2,
    'stocking_date': '2025-01-01',
    'closed_at': '2025-04-30T20:00:00Z',
    'closed_date': '2025-05-01',
    'harvest_date': '2025-04-29',
    'total_seed': 250000,
    'check_tray_count': 2,
    'previous_feed_kg': 100,
    'previous_feed_through': '2025-01-02',
    'total_feed_kg': 125,
  },
  'feeds': [
    {
      'feed_date': '2025-01-01',
      'session_number': 1,
      'quantity_kg': 70,
      'display_name_snapshot': 'Saved outside feed',
    },
    {
      'feed_date': '2025-01-03',
      'session_number': 2,
      'quantity_kg': 25,
      'cost_snapshot': 900,
    },
  ],
  'applications': [
    {
      'treatment_date': '2025-01-03',
      'display_name_snapshot': 'Saved medicine',
      'quantity': 2,
      'unit': 'kg',
      'amount': 100,
    },
  ],
  'counts': [
    {'sample_date': '2025-04-28', 'count_value': 40},
  ],
  'microbiology_reports': [
    {'report_date': '2025-03-01', 'yellow_colonies': 1, 'green_colonies': 2},
  ],
  'harvests': [
    {
      'harvest_date': '2025-04-29',
      'weight_kg': 3000,
      'count_per_kg': 40,
      'total_price': 400000,
    },
  ],
  'expenses': [
    {'expense_date': '2025-01-01', 'category': 'PL purchase', 'amount': 38000},
  ],
  'financials': {
    'seed_and_transport_rupees': 38000,
    'other_manual_expenses_rupees': 0,
    'total_feed_kg': 125,
    'total_feed_cost_rupees': 900,
    'application_expenses_rupees': 100,
    'realized_harvest_revenue_rupees': 400000,
    'total_expenditure': 39000,
    'costs_complete': false,
    'has_unpriced_harvests': true,
  },
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('decodes the actual SQL RPC fixture with every category', () {
    final json =
        jsonDecode(
              File(
                'test/fixtures/pond_cycle_history_rpc.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final data = PondCycleArchive.fromJson(
      json,
      'af300000-0000-0000-0000-000000000001',
    );
    expect(data.cycle.number, 7);
    expect(data.cycle.totalSeed, 125000);
    expect(data.totalFeedUsed, 7);
    expect(data.totalHarvestKg, 2);
    expect(data.cycle.hasOverlappingHarvests, isTrue);
    expect(data.history.applications.single.name, 'History treatment 7');
    expect(data.history.feedEntries.single.productName, 'History feed 1');
    expect(data.history.trayChecks.single.readings, ['EMPTY', 'FEW']);
    expect(data.history.waterReports.single.measurements['ph'], 7.5);
    expect(data.history.vibrioReports.single.totalVibrioCount, 8);
    expect(data.history.harvestRecords, hasLength(2));
    expect(data.history.financials!.realizedHarvestRevenueRupees, 200);
    expect(data.totalExpenditure, 197);
    expect(data.history.cropCycles.single.stockings.single.bonusPl, 25000);
    expect(data.history.financials!.expenses, hasLength(3));
  });
  test(
    'decodes recorded snapshots, farm day, independent harvest date and authoritative feed',
    () {
      final data = PondCycleArchive.fromJson(archiveFixture(), 'pond-a');
      expect(data.cycle.number, 2);
      expect(data.cycle.closedAt, DateTime(2025, 5, 1));
      expect(data.cycle.harvestDate, DateTime(2025, 4, 29));
      expect(data.totalFeedUsed, 125);
      expect(data.history.feedEntries.first.productName, 'Saved outside feed');
      expect(data.history.applications.single.name, 'Saved medicine');
      expect(data.history.vibrioReports.single.totalVibrioCount, 3);
      expect(data.totalExpenditure, 39000);
      expect(data.costsComplete, isFalse);
      expect(data.revenueComplete, isFalse);
      expect(data.history.financials!.countPrices, isEmpty);
      expect(data.history.cropCycles, hasLength(1));
    },
  );
  test(
    'fallback operational total respects opening-feed cutoff without deleting recorded rows',
    () {
      final json = archiveFixture();
      (json['cycle'] as Map).remove('total_feed_kg');
      json['financials'] = null;
      json['expenses'] = [];
      final data = PondCycleArchive.fromJson(json, 'pond-a');
      expect(data.totalFeedUsed, 125);
      expect(data.history.feedEntries, hasLength(2));
      expect(data.history.financials, isNull);
    },
  );
  test(
    'overlapping quick and formal harvest records do not double count summary',
    () {
      final json = archiveFixture();
      json['harvests'] = [
        {
          'harvest_date': '2025-04-29',
          'weight_kg': 1000,
          'count_per_kg': 40,
          'source': 'QUICK_INPUT',
        },
        {
          'harvest_date': '2025-04-29',
          'weight_kg': 1000,
          'count_per_kg': 40,
          'source': 'DEAL_FINALIZATION',
          'revenue_excluded_from_estimate': true,
        },
      ];
      final data = PondCycleArchive.fromJson(json, 'pond-a');
      expect(data.totalHarvestKg, 1000);
      expect(data.history.harvestRecords, hasLength(2));
      (json['cycle'] as Map)['total_harvest_kg'] = 900;
      expect(PondCycleArchive.fromJson(json, 'pond-a').totalHarvestKg, 900);
    },
  );
  test('malformed financial values fail instead of becoming zero', () {
    for (final value in ['unknown', 'NaN', 'Infinity']) {
      final json = archiveFixture();
      (json['financials'] as Map)['total_feed_cost_rupees'] = value;
      expect(
        () => PondCycleArchive.fromJson(json, 'pond-a'),
        throwsFormatException,
      );
    }
  });
  test(
    'live request scopes pond and cycle and rejects mismatched returned identity',
    () async {
      var wrong = false;
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.pathSegments.last, 'get_pond_cycle_history');
          expect(jsonDecode(request.body), {
            'p_pond': 'pond-a',
            'p_crop': 'old',
          });
          final json = archiveFixture();
          if (wrong) (json['cycle'] as Map)['id'] = 'other';
          return http.Response(
            jsonEncode(json),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = PondCycleHistoryRepository(demo: false, client: client);
      expect((await repo.load('pond-a', 'old')).cycle.id, 'old');
      wrong = true;
      await expectLater(repo.load('pond-a', 'old'), throwsFormatException);
    },
  );
  test(
    'demo selected crop never borrows current crop costs and same-day explicit rows remain isolated',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond-a',
            'name': 'A',
            'stocking_date': '2026-01-01',
            'total_pl_price_rupees': 999999,
          }),
        ],
        QuickInputRepository.cyclesKey: [
          jsonEncode({
            'id': 'old',
            'pond_id': 'pond-a',
            'stocking_date': '2025-01-01',
            'closed_at': '2025-05-01',
            'total_seed': 100000,
            'total_pl_price_rupees': 38000,
            'previous_feed_kg': 100,
            'previous_feed_through': '2025-01-02',
          }),
          jsonEncode({
            'id': 'new',
            'pond_id': 'pond-a',
            'stocking_date': '2026-01-01',
            'total_seed': 999999,
            'total_pl_price_rupees': 888888,
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'pond-a',
            'crop_id': 'old',
            'feed_date': '2025-01-01',
            'session_number': 1,
            'quantity_kg': 70,
            'cost_snapshot': 100,
          }),
          jsonEncode({
            'pond_id': 'pond-a',
            'crop_id': 'old',
            'feed_date': '2025-01-03',
            'session_number': 1,
            'quantity_kg': 25,
            'cost_snapshot': 20,
          }),
          jsonEncode({
            'pond_id': 'pond-a',
            'crop_id': 'new',
            'feed_date': '2025-01-03',
            'session_number': 1,
            'quantity_kg': 999,
            'cost_snapshot': 999,
          }),
        ],
        'aqualedger.demo.pond_harvest_records.v1': [
          jsonEncode({
            'pond_id': 'pond-a',
            'crop_id': 'old',
            'harvest_date': '2025-04-29',
            'weight_kg': 3000,
            'count_per_kg': 40,
            'total_price': 400000,
          }),
        ],
      });
      final old = await PondCycleHistoryRepository(
        demo: true,
      ).load('pond-a', 'old');
      expect(old.history.feedEntries, hasLength(2));
      expect(old.history.financials!.seedAndTransportRupees, 38000);
      expect(old.totalFeedUsed, 125);
      expect(old.cycle.harvestDate, DateTime(2025, 4, 29));
      final saved = (await SharedPreferences.getInstance())
          .getStringList(QuickInputRepository.cyclesKey)!
          .map((raw) => jsonDecode(raw) as Map)
          .toList();
      expect(saved.map((row) => row['cycle_number']), [1, 2]);
      final again = await PondOverviewRepository(demo: true).cycles('pond-a');
      expect(again.map((cycle) => cycle.number), [2, 1]);
    },
  );
}
