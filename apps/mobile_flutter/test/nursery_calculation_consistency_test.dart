import 'dart:convert';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/shared_pond_insights.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqualedger_mobile/core/data/demo_store_transfers.dart';

String day(DateTime d) => d.toIso8601String().substring(0, 10);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = day(DateTime.now());
  final start = day(DateTime.now().subtract(const Duration(days: 25)));
  final cutoff = day(DateTime.now().subtract(const Duration(days: 1)));
  for (final newFeed in [0, 20]) {
    test('opening50 plus $newFeed daily feed', () async {
      final source = {
        'id': 'a',
        'farm_id': 'farm',
        'name': 'Nursery',
        'status': 'ACTIVE',
        'stocking_date': start,
        'purchased_pl': 500000,
        'bonus_pl': 0,
        'current_crop_id': 'crop-a',
        'check_tray_count': 3,
        'area_square_meters': 4000,
        'species': 'VANNAMEI',
        'previous_feed_kg': 50,
        'previous_feed_through': cutoff,
        'registered_on': today,
      };
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode(source),
          jsonEncode({
            'id': 'b',
            'farm_id': 'farm',
            'name': 'Growout',
            'status': 'CLOSED',
            'area_square_meters': 4000,
            'check_tray_count': 3,
          }),
        ],
        QuickInputRepository.cyclesKey: [
          jsonEncode({
            ...source,
            'id': 'crop-a',
            'pond_id': 'a',
            'total_seed': 500000,
            'cycle_number': 1,
          }),
        ],
        QuickInputRepository.feedKey: [
          if (newFeed > 0)
            jsonEncode({
              'pond_id': 'a',
              'crop_id': 'crop-a',
              'feed_date': today,
              'quantity_kg': newFeed,
              'session_number': 1,
            }),
        ],
      });
      final overview = PondOverviewRepository(demo: true);
      final before = await overview.cropFeedBreakdown('a');
      expect(before!.totalKg, 50 + newFeed);
      final nursery = NurseryShiftingRepository(demo: true);
      await nursery.saveShift(
        NurseryShiftRequest(
          requestId: 'audit-transfer',
          sourcePondId: 'a',
          destinationPondId: 'b',
          shiftDate: DateTime.parse(today),
          shiftedPl: 100000,
          shiftedWeightKg: 250,
          shrimpSizeValue: 2.5,
          shrimpSizeUnit: 'g',
        ),
      );
      final after = await overview.cropFeedBreakdown('a');
      final insights = await DemoAppRepository().pondInsights('a');
      final recipientInsights = await DemoAppRepository().pondInsights('b');

      expect(after!.totalKg, (50 + newFeed) * .8);
      expect(insights.totalFeedKg, (50 + newFeed) * .8);
      expect(recipientInsights.totalFeedKg, (50 + newFeed) * .2);
    });
  }
  test('shared Insights uses net outgoing feed in FCR', () {
    final result = sharedPondInsightsFromRecords(
      pond: {
        'species': 'VANNAMEI',
        'doc': 25,
        'total_stocked_pl': 500000,
        'area_square_meters': 4000,
      },
      cycle: {
        'stocking_date': start,
        'registered_on': today,
        'previous_feed_kg': 50,
        'previous_feed_through': cutoff,
      },
      history: PondHistory(
        feedEntries: [],
        applications: [],
        counts: [],
        feedTransfers: [
          PondFeedTransferHistoryEntry(
            date: DateTime.parse(today),
            otherPondName: 'Growout',
            incoming: false,
            feedKg: 10,
            shiftedPl: 100000,
            sourceRemainingPlBefore: 500000,
          ),
        ],
      ),
    );
    final biomass = (result!['estimated_biomass_kg'] as num).toDouble();
    expect(result['fcr'], closeTo(40 / biomass, 1e-10));
  });

  test(
    'cumulative rounding conserves a three gram and three paise pool',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'a',
            'current_crop_id': 'crop-a',
            'stocking_date': start,
            'previous_feed_kg': .003,
            'previous_feed_through': cutoff,
          }),
        ],
        'aqualedger.demo.daily_other_expenses.v1': [
          jsonEncode({
            'pond_id': 'a',
            'crop_id': 'crop-a',
            'expense_date': today,
            'amount': .03,
          }),
        ],
        NurseryShiftingRepository.demoKey: [
          for (var i = 0; i < 4; i++)
            jsonEncode({
              'id': 't$i',
              'source_pond_id': 'a',
              'source_crop_id': 'crop-a',
              'destination_pond_id': 'd$i',
              'destination_crop_id': 'c$i',
              'shift_date': today,
              'pl_shifted': 100000,
              'source_original_stocked_pl': 500000,
              'integrity_version': 2,
            }),
        ],
      });
      final rows = demoStoreTransfers(await SharedPreferences.getInstance());
      expect(rows.map((r) => r['inherited_feed_kg']), [.001, 0, .001, 0]);
      expect(rows.map((r) => r['other_cost_rupees']), [.01, 0, .01, 0]);
      expect(
        (await PondOverviewRepository(
          demo: true,
        ).cropFeedBreakdown('a'))!.totalKg,
        closeTo(.001, 1e-12),
      );
    },
  );
  test(
    'same-day old crop feed and counts cannot appear in the new crop',
    () async {
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'a',
            'farm_id': 'farm',
            'name': 'Reused',
            'status': 'ACTIVE',
            'current_crop_id': 'new',
            'stocking_date': today,
            'culture_origin_date': day(
              DateTime.now().subtract(const Duration(days: 50)),
            ),
            'purchased_pl': 100000,
            'area_square_meters': 4000,
            'species': 'VANNAMEI',
            'previous_feed_kg': 0,
            'previous_feed_through': today,
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'a',
            'crop_id': 'old',
            'feed_date': today,
            'quantity_kg': 12,
            'session_number': 1,
          }),
        ],
        QuickInputRepository.feedDetailsKey: [
          jsonEncode({
            'pond_id': 'a',
            'crop_id': 'old',
            'feed_date': today,
            'fasting': true,
          }),
        ],
        'aqualedger.demo.counts.v1': [
          jsonEncode({
            'id': 'old-count',
            'pond_id': 'a',
            'crop_id': 'old',
            'sample_date': today,
            'count_value': 50,
          }),
        ],
      });
      expect(
        (await QuickInputRepository(
          demo: true,
        ).feedDay('a', DateTime.now())).rows,
        isEmpty,
      );
      expect(
        (await PondOverviewRepository(
          demo: true,
        ).cropFeedBreakdown('a'))!.totalKg,
        0,
      );
      final insights = await DemoAppRepository().pondInsights('a');
      expect(insights.averageBodyWeightG, isNull);
      expect(insights.totalFeedKg, 0);
      expect(insights.estimatedBiomassKg, isNull);
      final repo = DemoAppRepository();
      await repo.saveCount(pondId: 'a', date: DateTime.now(), count: 100);
      expect((await repo.farmerPonds()).single.estimatedBiomassKg, isNull);
      final prefs = await SharedPreferences.getInstance();
      final counts = prefs
          .getStringList('aqualedger.demo.counts.v1')!
          .map((raw) => jsonDecode(raw) as Map)
          .toList();
      expect(counts, hasLength(2));
      expect(
        counts.singleWhere((row) => row['crop_id'] == 'old')['count_value'],
        50,
      );
      await repo.saveFeed(
        pondId: 'a',
        date: DateTime.now(),
        session: 1,
        feedProductId: 'manual',
        quantityKg: 3,
        idempotencyKey: 'new-feed',
      );
      await repo.deleteFeed(pondId: 'a', date: DateTime.now(), session: 1);
      final feeds = prefs
          .getStringList(QuickInputRepository.feedKey)!
          .map((raw) => jsonDecode(raw) as Map)
          .toList();
      expect(feeds, hasLength(1));
      expect(feeds.single['crop_id'], 'old');
      expect(feeds.single['quantity_kg'], 12);
    },
  );
}
