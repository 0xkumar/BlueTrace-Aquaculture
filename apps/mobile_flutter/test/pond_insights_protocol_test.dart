import 'dart:convert';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/blind_feed.dart';
import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:aqualedger_mobile/core/domain/quick_input.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String day(DateTime date) => date.toIso8601String().substring(0, 10);

void main() {
  test(
    'a count provides weight and feed rate even without yesterday feed',
    () async {
      final today = DateTime.now();
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond',
            'stocking_date': day(today.subtract(const Duration(days: 45))),
            'species': 'VANNAMEI',
            'purchased_pl': 125000,
            'previous_feed_kg': 1000,
          }),
        ],
        'aqualedger.demo.counts.v1': [
          jsonEncode({
            'pond_id': 'pond',
            'sample_date': day(today),
            'count_value': 50,
          }),
        ],
        'aqualedger.demo.feed.v1': [
          jsonEncode({
            'pond_id': 'pond',
            'feed_date': day(today.add(const Duration(days: 1))),
            'quantity_kg': 200,
          }),
        ],
      });
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.averageBodyWeightG, 20);
      expect(data.feedPercent, 2.43);
      expect(data.estimatedBiomassKg, isNull);
      expect(data.estimatedSurvivalPercent, isNull);
      expect(data.fcr, isNull);
      expect(data.totalFeedKg, 1000);
    },
  );

  test('old count keeps its basis and feed dates when totals change', () async {
    final today = DateTime.now();
    final sample = today.subtract(const Duration(days: 6));
    SharedPreferences.setMockInitialValues({
      QuickInputRepository.pondsKey: [
        jsonEncode({
          'id': 'pond',
          'stocking_date': day(today.subtract(const Duration(days: 50))),
          'species': 'VANNAMEI',
          'purchased_pl': 125000,
          'previous_feed_kg': 1000,
        }),
      ],
      'aqualedger.demo.counts.v1': [
        jsonEncode({
          'pond_id': 'pond',
          'sample_date': day(sample),
          'count_value': 50,
        }),
      ],
      'aqualedger.demo.feed.v1': [
        jsonEncode({
          'pond_id': 'pond',
          'feed_date': day(sample.subtract(const Duration(days: 1))),
          'quantity_kg': 48.6,
        }),
      ],
    });
    final repository = DemoAppRepository();
    final first = await repository.pondInsights('pond');
    final prefs = await SharedPreferences.getInstance();
    final rows = prefs.getStringList('aqualedger.demo.feed.v1')!;
    await prefs.setStringList('aqualedger.demo.feed.v1', [
      ...rows,
      jsonEncode({
        'pond_id': 'pond',
        'feed_date': day(today),
        'quantity_kg': 100,
      }),
    ]);
    final retained = await repository.pondInsights('pond');
    expect(retained.estimatedBiomassKg, closeTo(2000, 1e-8));
    expect(retained.estimatedBiomassKg, first.estimatedBiomassKg);
    expect(day(retained.estimateBasisDate!), day(sample));
    expect(
      day(retained.feedDate!),
      day(sample.subtract(const Duration(days: 1))),
    );
    expect(retained.calculatedAt, first.calculatedAt);
    expect(retained.totalFeedKg, closeTo(first.totalFeedKg! + 100, 1e-8));
  });

  for (final doc in [25, 26, 30, 31, 44, 45, 46]) {
    test('DOC $doc selects density or count calculations correctly', () async {
      final today = DateTime.now();
      final stocked = day(today.subtract(Duration(days: doc)));
      final settings = <String, Object>{
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond',
            'stocking_date': stocked,
            'species': 'VANNAMEI',
            'purchased_pl': 125000,
            'area_square_meters': 10000,
            'previous_feed_kg': 1000,
          }),
        ],
        'aqualedger.demo.feed.v1': [
          jsonEncode({
            'pond_id': 'pond',
            'feed_date': day(today.subtract(const Duration(days: 1))),
            'quantity_kg': 48.6,
          }),
        ],
      };
      SharedPreferences.setMockInitialValues(settings);
      final repository = DemoAppRepository();
      final withoutCount = await repository.pondInsights('pond');
      if (doc <= 25) {
        expect(withoutCount.estimatedSurvivalPercent, 95);
      } else if (doc <= 45) {
        final weight = withoutCount.averageBodyWeightG!;
        final biomass =
            48.6 / (PondInsightsProtocol.feedPercent(weight)! / 100);
        expect(withoutCount.estimatedBiomassKg, closeTo(biomass, 1e-8));
        expect(
          withoutCount.estimatedSurvivalPercent,
          closeTo((biomass * 1000 / weight).round() / 125000 * 100, 1e-8),
        );
        expect(withoutCount.estimateMethod, 'DENSITY_FEED');
      } else {
        expect(withoutCount.estimatedSurvivalPercent, isNull);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.demo.counts.v1', [
        jsonEncode({
          'pond_id': 'pond',
          'sample_date': day(today),
          'count_value': 50,
        }),
      ]);
      final withCount = await repository.pondInsights('pond');
      if (doc <= 30) {
        expect(
          withCount.estimatedSurvivalPercent,
          withoutCount.estimatedSurvivalPercent,
        );
        expect(withCount.estimatedBiomassKg, withoutCount.estimatedBiomassKg);
        expect(withCount.averageBodyWeightG, withoutCount.averageBodyWeightG);
        expect(
          withCount.estimateMethod,
          doc <= 25 ? 'DENSITY_DOC' : 'DENSITY_FEED',
        );
      } else {
        expect(withCount.averageBodyWeightG, 20);
        expect(withCount.estimatedBiomassKg, closeTo(2000, 1e-8));
        expect(withCount.estimatedSurvivalPercent, closeTo(80, 1e-8));
        expect(withCount.estimateMethod, 'YESTERDAY_FEED');
      }
    });
  }

  test(
    'running-cycle previous feed is required and save retries retain it once',
    () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      const pond = QuickPond({
        'id': 'new',
        'name': 'Pond',
        'farm_id': 'farm',
        'status': 'ACTIVE',
        'purchased_pl': 0,
        'bonus_pl': 0,
      });
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
      });
      final repository = QuickInputRepository(demo: true);
      Future<void> start(double? previous) => repository.createCycle(
        pond,
        requestId: 'saved-crop',
        totalSeed: 125000,
        stockingDate: today.subtract(const Duration(days: 2)),
        batchMonth: today,
        trays: 3,
        hatchery: 'Hatchery',
        species: Species.vannamei,
        previousFeedKg: previous,
      );
      await expectLater(start(null), throwsFormatException);
      await start(1200);
      await start(1200);
      await expectLater(start(1201), throwsFormatException);
      final preferences = await SharedPreferences.getInstance();
      final cycles = preferences.getStringList(QuickInputRepository.cyclesKey)!;
      expect(cycles, hasLength(1));
      final saved = jsonDecode(cycles.single) as Map<String, dynamic>;
      expect(saved['previous_feed_kg'], 1200);
      expect(saved['registration_kind'], 'EXISTING_CROP');
      expect(
        saved['previous_feed_through'],
        day(today.subtract(const Duration(days: 1))),
      );
    },
  );

  test(
    'previous feed starts at a two-calendar-day delay independently of classification',
    () {
      final stocked = DateTime(2026, 10, 1, 23);
      expect(
        PondInsightsProtocol.requiresPreviousFeed(
          stocked,
          DateTime(2026, 10, 1),
        ),
        isFalse,
      );
      expect(
        PondInsightsProtocol.requiresPreviousFeed(
          stocked,
          DateTime(2026, 10, 2),
        ),
        isFalse,
      );
      expect(
        PondInsightsProtocol.requiresPreviousFeed(
          stocked,
          DateTime(2026, 10, 3),
        ),
        isTrue,
      );
      expect(
        PondInsightsProtocol.requiresPreviousFeed(
          stocked,
          DateTime(2026, 10, 4),
        ),
        isTrue,
      );
    },
  );

  for (final delay in [0, 1]) {
    test(
      'registration after $delay days accepts no previous feed and has a complete total',
      () async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        const pond = QuickPond({
          'id': 'new',
          'name': 'Pond',
          'farm_id': 'farm',
          'status': 'ACTIVE',
          'purchased_pl': 0,
          'bonus_pl': 0,
          'area_square_meters': 10000,
        });
        SharedPreferences.setMockInitialValues({
          QuickInputRepository.pondsKey: [jsonEncode(pond.data)],
        });
        await QuickInputRepository(demo: true).createCycle(
          pond,
          requestId: 'new-crop',
          totalSeed: 100000,
          stockingDate: today.subtract(Duration(days: delay)),
          batchMonth: today,
          trays: 3,
          hatchery: 'Hatchery',
          species: Species.vannamei,
        );
        final data = await DemoAppRepository().pondInsights('new');
        expect(data.totalFeedComplete, isTrue);
        expect(data.totalFeedKg, 0);
        expect(data.fcr, 0);
      },
    );
  }

  test(
    'stocking is DOC 0; transition begins at 31 and count is required at 46',
    () {
      expect(
        daysOfCulture(DateTime(2026, 10, 18, 23), DateTime(2026, 10, 18)),
        0,
      );
      expect(
        daysOfCulture(DateTime(2026, 10, 19), DateTime(2026, 10, 18, 23)),
        1,
      );
      for (final doc in [0, 25, 30]) {
        expect(
          PondInsightsProtocol.stage(doc),
          PondInsightsStage.densityEstimate,
        );
      }
      for (final doc in [31, 44, 45]) {
        expect(
          PondInsightsProtocol.stage(doc),
          PondInsightsStage.optionalCount,
        );
      }
      for (final doc in [46, 100]) {
        expect(
          PondInsightsProtocol.stage(doc),
          PondInsightsStage.countRequired,
        );
      }
    },
  );

  test(
    'registration is Case 2 even one or two calendar days after stocking',
    () {
      final registered = DateTime(2026, 10, 18);
      expect(
        PondInsightsProtocol.registration(registered, registered),
        PondCycleRegistration.sameDay,
      );
      for (final delay in [1, 2, 40]) {
        expect(
          PondInsightsProtocol.registration(
            registered.subtract(Duration(days: delay)),
            registered,
          ),
          PondCycleRegistration.existingCrop,
        );
      }
    },
  );

  test(
    'density curve preserves supplied examples and extends uniformly to 300 per m²',
    () {
      expect(PondInsightsProtocol.weightByDensity(density: 8, doc: 0), .01);
      expect(
        PondInsightsProtocol.weightByDensity(density: 8, doc: 30),
        closeTo(4.576747459, 1e-8),
      );
      expect(
        PondInsightsProtocol.weightByDensity(density: 8, doc: 50),
        closeTo(10.000459, 1e-8),
      );
      expect(
        PondInsightsProtocol.weightByDensity(density: 8, doc: 60),
        closeTo(13.21158193, 1e-8),
      );
      expect(
        PondInsightsProtocol.weightByDensity(density: 301, doc: 30),
        isNull,
      );
      expect(
        PondInsightsProtocol.weightByDensity(density: .5, doc: 30),
        isNull,
      );
      for (final (density, days) in [
        (125.0, 75),
        (168.75, 80),
        (212.5, 85),
        (256.25, 90),
        (300.0, 95),
      ]) {
        expect(PondInsightsProtocol.daysTo10g(density), days.toDouble());
        expect(
          PondInsightsProtocol.weightByDensity(density: density, doc: days),
          closeTo(10.000459, 1e-8),
        );
      }
      expect(PondInsightsProtocol.daysTo10g(200), closeTo(83.5714285714, 1e-8));
    },
  );

  test(
    'weight chart preserves supplied rates and interpolates within its bounds',
    () {
      expect(PondInsightsProtocol.feedPercent(.01), 184.95);
      expect(PondInsightsProtocol.feedPercent(3.50), 5);
      expect(PondInsightsProtocol.feedPercent(3.51), 5.89);
      expect(PondInsightsProtocol.feedPercent(3.505), closeTo(5.445, 1e-8));
      expect(PondInsightsProtocol.feedPercent(10), 3.33);
      expect(PondInsightsProtocol.feedPercent(20), 2.43);
      expect(PondInsightsProtocol.feedPercent(30), 2);
      expect(PondInsightsProtocol.feedPercent(30.01), isNull);
    },
  );

  test('insights blind feeding includes DOC 25 and stops at DOC 26', () {
    expect(
      BlindFeedCalculator.forInsights(
        totalShrimp: 100000,
        doc: 14,
      )!.totalFeedKg,
      5.5,
    );
    expect(
      BlindFeedCalculator.forInsights(
        totalShrimp: 350000,
        doc: 25,
      )!.totalFeedKg,
      36.05,
    );
    expect(
      BlindFeedCalculator.forInsights(totalShrimp: 100000, doc: 26),
      isNull,
    );
    expect(
      BlindFeedCalculator.forInsights(totalShrimp: 100000, doc: 30),
      isNull,
    );
    expect(
      BlindFeedCalculator.forInsights(totalShrimp: 100000, doc: 31),
      isNull,
    );
    expect(
      BlindFeedCalculator.forInsights(totalShrimp: 100000, doc: 0)!.totalFeedKg,
      2,
    );
  });

  test(
    'running crop includes previous feed once and today determines current biomass',
    () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final start = today.subtract(const Duration(days: 45));
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond',
            'stocking_date': day(start),
            'species': 'VANNAMEI',
            'purchased_pl': 125000,
            'bonus_pl': 0,
            'area_square_meters': 15625,
            'previous_feed_kg': 1000,
            'previous_feed_through': day(
              today.subtract(const Duration(days: 1)),
            ),
            'registration_kind': 'EXISTING_CROP',
          }),
        ],
        QuickInputRepository.feedKey: [
          jsonEncode({
            'pond_id': 'pond',
            'feed_date': day(today.subtract(const Duration(days: 1))),
            'quantity_kg': 48.6,
          }),
          jsonEncode({
            'pond_id': 'pond',
            'feed_date': day(today),
            'quantity_kg': 100,
          }),
        ],
        'aqualedger.demo.counts.v1': [
          jsonEncode({
            'pond_id': 'pond',
            'sample_date': day(today.subtract(const Duration(days: 2))),
            'count_value': 50,
          }),
          jsonEncode({
            'pond_id': 'pond',
            'sample_date': day(today.subtract(const Duration(days: 12))),
            'count_value': 62.5,
          }),
        ],
      });
      final data = await DemoAppRepository().pondInsights('pond');
      final biomass = 100 / (PondInsightsProtocol.feedPercent(20)! / 100);
      expect(data.estimatedBiomassKg, closeTo(biomass, 1e-8));
      expect(
        data.estimatedSurvivalPercent,
        closeTo((biomass * 1000 / 20).round() / 125000 * 100, 1e-8),
      );
      expect(
        data.totalFeedKg,
        1100,
      ); // Yesterday was already in the previous total.
      expect(data.fcr, closeTo(1100 / biomass, 1e-8));
      expect(data.dailyGrowthG, closeTo(.4, 1e-8));
      expect(data.weeklyGrowthG, closeTo(2.8, 1e-8));
    },
  );

  test(
    'DOC 25 uses 95 percent of stocked PL for density and biomass',
    () async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      SharedPreferences.setMockInitialValues({
        QuickInputRepository.pondsKey: [
          jsonEncode({
            'id': 'pond',
            'stocking_date': day(today.subtract(const Duration(days: 25))),
            'species': 'VANNAMEI',
            'purchased_pl': 200000,
            'area_square_meters': 23750,
            'previous_feed_kg': 1200,
            'registration_kind': 'EXISTING_CROP',
          }),
        ],
      });
      final data = await DemoAppRepository().pondInsights('pond');
      final weight = PondInsightsProtocol.weightByDensity(density: 8, doc: 25)!;
      expect(data.averageBodyWeightG, weight);
      expect(data.totalStockedPl, 200000);
      expect(data.estimatedPopulation, 190000);
      expect(data.estimatedBiomassKg, closeTo(190000 * weight / 1000, 1e-6));
      expect(data.estimatedSurvivalPercent, 95);
      expect(data.totalFeedKg, 1200);
      expect(data.fcr, closeTo(1200 / (190000 * weight / 1000), 1e-8));
    },
  );
}
