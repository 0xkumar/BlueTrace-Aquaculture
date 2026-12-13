import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/domain/blind_feed.dart';
import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _day(DateTime date) => date.toIso8601String().substring(0, 10);
final _today = DateTime(
  DateTime.now().year,
  DateTime.now().month,
  DateTime.now().day,
);
String _ago(int days) => _day(_today.subtract(Duration(days: days)));
const _countsKey = 'aqualedger.demo.counts.v1';
const _transfersKey = 'aqualedger.demo.nursery_transfers.v1';

Map<String, dynamic> _pond(
  int doc, {
  String id = 'pond',
  int pl = 100000,
  double area = 2500,
}) => {
  'id': id,
  'name': id,
  'location_updated_at': _ago(0),
  'boundary_geojson': {
    'type': 'Polygon',
    'coordinates': [
      [
        [80.6, 16.8],
        [80.61, 16.8],
        [80.6, 16.81],
        [80.6, 16.8],
      ],
    ],
  },
  'current_crop_id': '$id-crop',
  'stocking_date': _ago(doc),
  'species': 'VANNAMEI',
  'purchased_pl': pl,
  'bonus_pl': 0,
  'area_square_meters': area,
  'registration_kind': 'SAME_DAY',
};
Map<String, dynamic> _feed(int ago, double kg, {String pond = 'pond'}) => {
  'pond_id': pond,
  'feed_date': _ago(ago),
  'quantity_kg': kg,
};
Map<String, dynamic> _count(int ago, double count) => {
  'pond_id': 'pond',
  'sample_date': _ago(ago),
  'count_value': count,
};
Map<String, dynamic> _shift(int ago, int pl, {String crop = 'pond-crop'}) => {
  'source_pond_id': 'pond',
  'source_crop_id': crop,
  'destination_pond_id': 'destination',
  'shift_date': _ago(ago),
  'pl_shifted': pl,
};
void _seed(
  Map<String, dynamic> pond, {
  List<Map<String, dynamic>> feeds = const [],
  List<Map<String, dynamic>> counts = const [],
  List<Map<String, dynamic>> shifts = const [],
}) => SharedPreferences.setMockInitialValues({
  QuickInputRepository.pondsKey: [jsonEncode(pond)],
  QuickInputRepository.feedKey: feeds.map(jsonEncode).toList(),
  _countsKey: counts.map(jsonEncode).toList(),
  _transfersKey: shifts.map(jsonEncode).toList(),
});

void main() {
  test(
    'DOC 87 today-only feed gives quantity-based FCR without any price',
    () async {
      final pond = _pond(87, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(1);
      _seed(
        pond,
        feeds: [_feed(0, 20), _feed(0, 28.6)],
        counts: [_count(0, 50)],
      );
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.averageDailyFeedKg, closeTo(48.6, 1e-8));
      expect(data.estimatedBiomassKg, closeTo(2000, 1e-8));
      expect(data.estimatedPopulation, 100000);
      expect(data.estimatedSurvivalPercent, 80);
      expect(data.totalFeedComplete, isTrue);
      expect(data.totalFeedKg, closeTo(1048.6, 1e-8));
      expect(data.fcr, closeTo(1048.6 / 2000, 1e-8));
      expect(_day(data.feedDate!), _ago(0));
      expect(data.fcrFrozen, isFalse);
      expect(data.feedCost, isNull);
      final summary = (await DemoAppRepository().farmerPonds()).single;
      expect(
        summary.estimatedBiomassKg,
        closeTo(data.estimatedBiomassKg!, 1e-8),
      );
    },
  );

  test(
    'today overrides yesterday while cumulative feed includes both once',
    () async {
      final pond = _pond(87, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(2);
      _seed(
        pond,
        feeds: [_feed(1, 24.3), _feed(0, 48.6)],
        counts: [_count(2, 50)],
      );
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.estimatedBiomassKg, closeTo(2000, 1e-8));
      expect(data.averageDailyFeedKg, 48.6);
      expect(_day(data.feedDate!), _ago(0));
      expect(data.totalFeedKg, closeTo(1072.9, 1e-8));
      expect(data.fcr, closeTo(1072.9 / 2000, 1e-8));
    },
  );

  test('yesterday remains fallback when today has no recorded feed', () async {
    final pond = _pond(87, pl: 125000)
      ..['previous_feed_kg'] = 1000
      ..['previous_feed_through'] = _ago(2);
    _seed(pond, feeds: [_feed(1, 48.6)], counts: [_count(0, 50)]);
    final data = await DemoAppRepository().pondInsights('pond');
    expect(data.estimatedBiomassKg, closeTo(2000, 1e-8));
    expect(_day(data.feedDate!), _ago(1));
    expect(data.fcr, closeTo(1048.6 / 2000, 1e-8));
  });

  test('without either day only count-derived weight is available', () async {
    _seed(_pond(87), feeds: [_feed(2, 48.6)], counts: [_count(0, 50)]);
    final data = await DemoAppRepository().pondInsights('pond');
    expect(data.averageBodyWeightG, 20);
    expect(data.feedPercent, 2.43);
    expect(data.estimatedBiomassKg, isNull);
    expect(data.fcr, isNull);
    expect(data.feedDate, isNull);
  });

  test(
    'unknown opening quantity leaves FCR unknown despite positive current biomass',
    () async {
      final pond = _pond(87)..remove('registration_kind');
      _seed(pond, feeds: [_feed(0, 48.6)], counts: [_count(0, 50)]);
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.estimatedBiomassKg, closeTo(2000, 1e-8));
      expect(data.totalFeedComplete, isFalse);
      expect(data.totalFeedKg, 48.6);
      expect(data.fcr, isNull);
    },
  );

  test(
    'today fasting is an explicit zero that overwrites a positive cached estimate',
    () async {
      _seed(_pond(87), feeds: [_feed(1, 48.6)], counts: [_count(0, 50)]);
      final repo = DemoAppRepository();
      expect((await repo.pondInsights('pond')).estimatedBiomassKg, isPositive);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('aqualedger.demo.feed_details.v1', [
        jsonEncode({'pond_id': 'pond', 'feed_date': _ago(0), 'fasting': true}),
      ]);
      final zero = await repo.pondInsights('pond');
      expect(zero.averageDailyFeedKg, 0);
      expect(zero.estimatedBiomassKg, 0);
      expect(zero.estimatedPopulation, 0);
      expect(zero.estimatedSurvivalPercent, 0);
      expect(_day(zero.feedDate!), _ago(0));
      expect(zero.fcr, isNull);
      expect((await repo.farmerPonds()).single.estimatedBiomassKg, 0);
    },
  );

  test(
    'today post-shift feed uses the remaining population instead of yesterday',
    () async {
      final pond = _pond(87)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(1);
      _seed(
        pond,
        feeds: [_feed(1, 48.6), _feed(0, 38.88)],
        counts: [_count(0, 50)],
        shifts: [_shift(0, 20000)],
      );
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.availablePl, 80000);
      expect(data.estimatedBiomassKg, closeTo(1600, 1e-8));
      expect(data.estimatedSurvivalPercent, 100);
      expect(_day(data.feedDate!), _ago(0));
      expect(data.fcr, closeTo(1038.88 / 1600, 1e-8));
    },
  );

  for (final doc in [26, 30, 31, 44, 45]) {
    test(
      'DOC $doc density weight with feed implies 80 percent survival',
      () async {
        final weight = PondInsightsProtocol.weightByDensity(
          density: 38,
          doc: doc,
        )!;
        final biomass = 80000 * weight / 1000;
        final feed = biomass * PondInsightsProtocol.feedPercent(weight)! / 100;
        _seed(_pond(doc), feeds: [_feed(1, feed)]);
        final data = await DemoAppRepository().pondInsights('pond');
        expect(data.averageBodyWeightG, weight);
        expect(data.estimatedBiomassKg, closeTo(biomass, 1e-8));
        expect(data.estimatedSurvivalPercent, closeTo(80, 1e-8));
        expect(data.estimateMethod, 'DENSITY_FEED');
        expect(data.fcr, closeTo(feed / biomass, 1e-8));
      },
    );
  }

  test(
    'missing daily feed retains density weight without assumed late biomass',
    () async {
      _seed(_pond(26));
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.averageBodyWeightG, isPositive);
      expect(data.feedPercent, isPositive);
      expect(data.estimatedBiomassKg, isNull);
      expect(data.estimatedSurvivalPercent, isNull);
      expect(data.fcr, isNull);
    },
  );

  test(
    'DOC 46 requires count and never falls back to modeled growth',
    () async {
      _seed(_pond(46), feeds: [_feed(1, 48.6)]);
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.averageBodyWeightG, isNull);
      expect(data.estimatedBiomassKg, isNull);
      expect(data.estimatedSurvivalPercent, isNull);
      expect(data.fcr, isNull);
    },
  );

  test(
    'source uses remaining PL while preserving original stocking history',
    () async {
      _seed(_pond(14), shifts: [_shift(1, 20000)]);
      final data = await DemoAppRepository().pondInsights('pond');
      final weight = PondInsightsProtocol.weightByDensity(
        density: 30.4,
        doc: 14,
      )!;
      expect(data.totalStockedPl, 100000);
      expect(data.availablePl, 80000);
      expect(data.shiftedPl, 20000);
      expect(data.averageBodyWeightG, weight);
      expect(data.estimatedPopulation, 76000);
      expect(data.estimatedBiomassKg, 76000 * weight / 1000);
      expect(data.estimatedSurvivalPercent, 95);
      expect(
        BlindFeedCalculator.forInsights(
          totalShrimp: data.availablePl!,
          doc: 14,
        )!.totalFeedKg,
        4.4,
      );
    },
  );

  test(
    'multiple current crop shifts accumulate and old crop shifts are excluded',
    () async {
      _seed(
        _pond(20),
        shifts: [
          _shift(10, 20000),
          _shift(2, 10000),
          _shift(1, 5000, crop: 'previous-crop'),
          _shift(30, 5000),
        ],
      );
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.availablePl, 70000);
      expect(data.shiftedPl, 30000);
      expect(data.estimatedSurvivalPercent, 95);
      expect(data.estimatedPopulation, 66500);
    },
  );

  test(
    'destination inherits DOC while using its own area and post-arrival records',
    () async {
      final destination = _pond(0, id: 'destination', pl: 20000, area: 1000)
        ..['culture_origin_date'] = _ago(20)
        ..['nursery_effective_date'] = _ago(0)
        ..remove('registration_kind');
      _seed(
        destination,
        feeds: [
          _feed(1, 50, pond: 'destination'),
          _feed(0, 12, pond: 'pond'),
        ],
      );
      final data = await DemoAppRepository().pondInsights('destination');
      expect(
        data.averageBodyWeightG,
        PondInsightsProtocol.weightByDensity(density: 19, doc: 20),
      );
      expect(data.availablePl, 20000);
      expect(data.estimatedPopulation, 19000);
      expect(data.totalFeedKg, 0);
      expect(data.totalFeedComplete, isTrue);
      expect(data.fcr, 0);
    },
  );

  test(
    'pre-shift feed cannot produce survival for a changed population',
    () async {
      _seed(_pond(30), feeds: [_feed(1, 48.6)], shifts: [_shift(0, 20000)]);
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.availablePl, 80000);
      expect(data.averageBodyWeightG, isPositive);
      expect(data.estimatedBiomassKg, isNull);
      expect(data.estimatedSurvivalPercent, isNull);
      expect(data.fcr, isNull);
    },
  );

  test(
    'old count freezes biomass and FCR while current total feed keeps increasing',
    () async {
      final pond = _pond(50, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(7);
      _seed(pond, feeds: [_feed(7, 48.6)], counts: [_count(6, 50)]);
      final repository = DemoAppRepository();
      final first = await repository.pondInsights('pond');
      expect(first.estimatedBiomassKg, closeTo(2000, 1e-8));
      expect(first.fcr, closeTo(.5, 1e-8));
      expect(first.fcrFrozen, isTrue);
      expect(_day(first.fcrBasisDate!), _ago(6));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        QuickInputRepository.feedKey,
        [_feed(7, 97.2), _feed(1, 60), _feed(0, 100)].map(jsonEncode).toList(),
      );
      final retained = await repository.pondInsights('pond');
      expect(retained.estimatedBiomassKg, first.estimatedBiomassKg);
      expect(retained.estimatedSurvivalPercent, first.estimatedSurvivalPercent);
      expect(retained.fcr, first.fcr);
      expect(retained.calculatedAt, first.calculatedAt);
      expect(retained.totalFeedKg, 1160);
      await prefs.setStringList(
        _countsKey,
        [_count(0, 40)].map(jsonEncode).toList(),
      );
      final updated = await repository.pondInsights('pond');
      final biomass = 100 / (PondInsightsProtocol.feedPercent(25)! / 100);
      expect(updated.fcrFrozen, isFalse);
      expect(updated.averageBodyWeightG, 25);
      expect(updated.estimatedBiomassKg, closeTo(biomass, 1e-8));
      expect(updated.fcr, closeTo(1160 / biomass, 1e-8));
      expect(_day(updated.fcrBasisDate!), _ago(0));
    },
  );

  test(
    'opening balance cannot invent a historical FCR before its cutoff',
    () async {
      final pond = _pond(50, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(1);
      _seed(pond, feeds: [_feed(7, 48.6)], counts: [_count(6, 50)]);
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.estimatedBiomassKg, closeTo(2000, 1e-8));
      expect(data.totalFeedKg, 1000);
      expect(data.fcr, isNull);
      expect(data.fcrFrozen, isTrue);
    },
  );

  test(
    'an outbound shift invalidates old count snapshot for the former population',
    () async {
      final pond = _pond(50, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(7);
      _seed(pond, feeds: [_feed(7, 48.6)], counts: [_count(6, 50)]);
      final repository = DemoAppRepository();
      final first = await repository.pondInsights('pond');
      expect(first.estimatedBiomassKg, isPositive);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_transfersKey, [jsonEncode(_shift(1, 25000))]);
      final after = await repository.pondInsights('pond');
      expect(after.availablePl, 100000);
      expect(after.averageBodyWeightG, 20);
      expect(after.estimatedBiomassKg, isNull);
      expect(after.estimatedSurvivalPercent, isNull);
      expect(after.fcr, isNull);
    },
  );

  test(
    'old count can use an eligible post-transfer dated feed estimate',
    () async {
      final pond = _pond(50, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(7);
      _seed(
        pond,
        feeds: [_feed(7, 48.6), _feed(1, 38.88)],
        counts: [_count(6, 50)],
        shifts: [_shift(1, 25000)],
      );
      final data = await DemoAppRepository().pondInsights('pond');
      expect(data.availablePl, 100000);
      expect(data.averageBodyWeightG, 20);
      expect(data.estimatedBiomassKg, closeTo(1600, 1e-8));
      expect(data.estimatedSurvivalPercent, 80);
      expect(_day(data.estimateBasisDate!), _ago(0));
      expect(_day(data.feedDate!), _ago(1));
      expect(data.fcrFrozen, isTrue);
      expect(data.fcr, closeTo(1038.88 / 1600, 1e-8));
    },
  );
  test(
    'resaving a count invalidates its retained calculation even when values match',
    () async {
      final pond = _pond(50, pl: 125000)
        ..['previous_feed_kg'] = 1000
        ..['previous_feed_through'] = _ago(7);
      _seed(pond, feeds: [_feed(7, 48.6)], counts: [_count(6, 50)]);
      final repository = DemoAppRepository();
      final first = await repository.pondInsights('pond');
      expect(first.estimatedBiomassKg, closeTo(2000, 1e-8));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.feedKey, [
        jsonEncode(_feed(7, 97.2)),
      ]);
      await repository.saveCount(
        pondId: 'pond',
        date: DateTime.parse(_ago(6)),
        count: 50,
      );
      final updated = await repository.pondInsights('pond');
      expect(updated.estimatedBiomassKg, closeTo(4000, 1e-8));
      expect(updated.fcr, closeTo(.25, 1e-8));
    },
  );
}
