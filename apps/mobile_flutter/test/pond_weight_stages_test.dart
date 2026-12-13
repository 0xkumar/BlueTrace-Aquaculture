import 'package:aqualedger_mobile/core/domain/pond_insights_protocol.dart';
import 'package:aqualedger_mobile/core/domain/pond_weight.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

PondSummary _pond(int doc, {double? count, int? age, DateTime? stocked}) =>
    PondSummary(
      id: 'pond',
      name: 'Pond A',
      species: Species.vannamei,
      doc: doc,
      todayFeedKg: 0,
      latestCount: count,
      countAgeDays: age,
      estimatedBiomassKg: null,
      status: DataStatus.good,
      purchasedPl: 100000,
      cultureStartDate: stocked,
    );

PondInsightsData _insights({
  String method = 'DENSITY_FEED',
  double? weight = 6.5,
  DateTime? basis,
  DateTime? calculated,
  DateTime? sampled,
}) => PondInsightsData(
  calculatedAt: calculated,
  averageDailyFeedKg: null,
  estimatedBiomassKg: null,
  estimatedPopulation: null,
  averageBodyWeightG: weight,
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
  estimatedStockValue: null,
  ruleVersion: PondInsightsProtocol.version,
  estimateMethod: method,
  estimateBasisDate: basis,
  countSampleDate: sampled,
);

void main() {
  for (final doc in [0, 25, 30]) {
    test('DOC $doc retains density estimate even with a supplied count', () {
      final date = DateTime(2026, 10, 20);
      final reading = PondWeightReading.fromInsights(
        _insights(weight: 2.5, basis: date),
        _pond(doc, count: 80, age: 0),
      );
      expect(reading.grams, 2.5);
      expect(reading.isEstimate, isTrue);
      expect(reading.calculatedOn, date);
      // An old count response cannot bypass the early density/DOC protocol.
      expect(
        PondWeightReading.fromInsights(
          _insights(method: 'YESTERDAY_FEED', weight: 12.5),
          _pond(doc, count: 80, age: 0),
        ).grams,
        isNull,
      );
    });
  }

  for (final doc in [31, 44, 45]) {
    test('DOC $doc keeps estimate until count is provided', () {
      final reading = PondWeightReading.fromInsights(_insights(), _pond(doc));
      expect(reading.grams, 6.5);
      expect(reading.isEstimate, isTrue);
      expect(reading.calculatedOn, isNull);
    });
    test(
      'DOC $doc uses supplied count and preserves saved calculation date',
      () {
        final basis = DateTime(2026, 10, 15);
        final sampled = DateTime(2026, 10, 14);
        final reading = PondWeightReading.fromInsights(
          _insights(
            method: 'YESTERDAY_FEED',
            weight: 12.5,
            basis: basis,
            calculated: DateTime(2026, 10, 22),
            sampled: sampled,
          ),
          _pond(doc, count: 80, age: 9),
        );
        expect(reading.grams, 12.5);
        expect(reading.isEstimate, isFalse);
        expect(reading.calculatedOn, basis);
        expect(reading.detail, 'Sampled Oct 14, 2026');
      },
    );
  }

  for (final doc in [46, 75]) {
    test('DOC $doc rejects a late model response without count or date', () {
      final reading = PondWeightReading.fromInsights(
        _insights(basis: DateTime(2026, 10, 22)),
        _pond(doc),
      );
      expect(reading.grams, isNull);
      expect(reading.isEstimate, isFalse);
      expect(reading.formatted, '—');
      expect(reading.calculatedOn, isNull);
    });
    test('DOC $doc uses count weight even without yesterday feed', () {
      final sampled = DateTime(2026, 10, 19);
      final reading = PondWeightReading.fromInsights(
        _insights(method: 'YESTERDAY_FEED', weight: 12.5, sampled: sampled),
        _pond(doc, count: 80, age: 4),
      );
      expect(reading.formatted, '12.50 g');
      expect(reading.isEstimate, isFalse);
      expect(reading.calculatedOn, sampled);
    });
  }

  test('a newer count replaces a delayed model response after DOC30', () {
    final reading = PondWeightReading.fromInsights(
      _insights(basis: DateTime(2026, 10, 22)),
      _pond(45, count: 80, age: 0),
    );
    expect(reading.grams, 12.5);
    expect(reading.isEstimate, isFalse);
    // The model's basis date cannot be reused for a different count reading.
    expect(reading.calculatedOn, isNull);
  });

  test(
    'only actual timestamps supply dates and missing weights have no date',
    () {
      final utc = DateTime.utc(2026, 10, 18, 18, 30);
      final reading = PondWeightReading.fromInsights(
        _insights(calculated: utc),
        _pond(31),
      );
      expect(reading.calculatedOn, utc.toLocal());
      for (final weight in [null, 0.0, -1.0, double.nan, double.infinity]) {
        final missing = PondWeightReading.fromInsights(
          _insights(weight: weight, basis: DateTime(2026, 10, 18)),
          _pond(31),
        );
        expect(missing.calculatedOn, isNull);
      }
    },
  );

  test(
    'late weight requires current count or a saved sample from this crop',
    () {
      for (final method in ['UNSUPPORTED', 'YESTERDAY_FEED']) {
        final missing = PondWeightReading.fromInsights(
          _insights(method: method, weight: 12.5),
          _pond(46),
        );
        expect(missing.grams, isNull);
        expect(missing.calculatedOn, isNull);
      }
      final older = PondWeightReading.fromInsights(
        _insights(
          method: 'YESTERDAY_FEED',
          weight: 12.5,
          sampled: DateTime(2026, 8, 1),
        ),
        _pond(46, stocked: DateTime(2026, 9, 1)),
      );
      expect(older.grams, isNull);
      final historical = PondWeightReading.fromInsights(
        _insights(
          method: 'YESTERDAY_FEED',
          weight: 12.5,
          sampled: DateTime(2026, 9, 20),
        ),
        _pond(46, stocked: DateTime(2026, 9, 1)),
      );
      expect(historical.grams, 12.5);
      expect(historical.isEstimate, isFalse);
      expect(historical.calculatedOn, DateTime(2026, 9, 20));
    },
  );

  test('previous crop or invalid count cannot supply fallback weight', () {
    final empty = _insights(method: 'YESTERDAY_FEED', weight: null);
    expect(
      PondWeightReading.fromInsights(
        empty,
        _pond(46, count: 80, age: 46),
      ).grams,
      isNull,
    );
    for (final count in [null, 0.0, -1.0, double.nan, double.infinity]) {
      expect(
        PondWeightReading.fromInsights(empty, _pond(46, count: count)).grams,
        isNull,
      );
    }
  });
}
