import 'package:aqualedger_mobile/core/domain/feeding_chart.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every printed row reproduces feed per lakh within chart rounding', () {
    for (final species in Species.values) {
      final rows = FeedingChart.rows(species);
      expect(rows, hasLength(48));
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        expect(row.abw, i + 3);
        expect(row.count, closeTo(1000 / row.abw, .051));
        final rate = FeedingChart.forCount(species, row.count);
        expect(rate.interpolated, isFalse);
        expect(rate.percent, row.percent);
        expect(
          ChartCalculations.dailyFeed(species, row.count, 100000),
          closeTo(row.feedPerLakh, .051),
          reason: '$species ${row.abw} g',
        );
        final feed = ChartCalculations.dailyFeed(species, row.count, 80000);
        expect(
          ChartCalculations.survivors(species, row.count, feed),
          closeTo(80000, 1e-8),
        );
        expect(
          ChartCalculations.biomass(species, row.count, feed),
          closeTo(80 * row.abw, 1e-8),
        );
      }
    }
  });
  test('species-specific owner values and feed codes are preserved', () {
    expect(
      ChartCalculations.dailyFeed(Species.tiger, 50, 100000),
      closeTo(58, 1e-9),
    );
    expect(
      ChartCalculations.dailyFeed(Species.vannamei, 50, 100000),
      closeTo(54, 1e-9),
    );
    expect(
      ChartCalculations.biomass(Species.tiger, 50, 58),
      closeTo(2000, 1e-9),
    );
    expect(
      ChartCalculations.survivors(Species.vannamei, 50, 54),
      closeTo(100000, 1e-8),
    );
    expect(FeedingChart.forCount(Species.tiger, 22.7).percent, 2.05);
    expect(FeedingChart.forCount(Species.vannamei, 25).percent, 1.75);
    expect(FeedingChart.tiger[24].code, '3L');
    expect(FeedingChart.vannamei[24].code, '3M');
    expect(FeedingChart.vannamei[24].alternateCode, '3L');
    expect(FeedingChart.vannamei.last.feedPerLakh, 75);
    expect(FeedingChart.tiger.last.feedPerLakh, 100);
    expect(FeedingChart.tiger.first.trayGramsPerKg, 1);
    expect(FeedingChart.tiger.last.trayGramsPerKg, 12);
  });
  test(
    'interpolation is linear in body weight; rounded counts select exact rows',
    () {
      final rate = FeedingChart.forCount(Species.tiger, 1000 / 20.5);
      expect(rate.interpolated, isTrue);
      expect(rate.percent, closeTo(2.85, 1e-10));
      expect(FeedingChart.forCount(Species.tiger, 41.7).abw, 24);
      expect(FeedingChart.forCount(Species.vannamei, 333.3).abw, 3);
    },
  );
  test('density uses volume for Vannamei and area for Tiger', () {
    final tiger = ChartCalculations.density(Species.tiger, 1, 100000);
    expect(tiger, closeTo(24.71053815, 1e-7));
    expect(
      ChartCalculations.density(Species.tiger, 1, 100000, depthMeters: 5),
      tiger,
    );
    expect(
      ChartCalculations.density(Species.vannamei, 1, 100000, depthMeters: 2),
      closeTo(tiger / 2, 1e-8),
    );
    expect(
      ChartCalculations.density(
        Species.vannamei,
        1,
        100000,
        depthMeters: 5 * .3048,
      ),
      closeTo(16.21426388, 1e-7),
    );
    expect(ChartCalculations.survivalPercent(80000, 100000), 80);
    expect(
      ChartCalculations.survivalPercent(120000, 100000),
      120,
    ); // Never silently clamp.
  });
  test('product dosage uses acres, feet and ppm', () {
    expect(
      ChartCalculations.pondWaterVolumeLiters(1, 1),
      closeTo(1233481.83754752, 1e-6),
    );
    expect(
      ChartCalculations.productAmount(1, 1, 25),
      closeTo(30.837045938688, 1e-9),
    );
    expect(
      ChartCalculations.productAmount(100000 / 4046.8564224, 2 / .3048, 25),
      closeTo(5000, 1e-9),
    );
  });
  test('disinfectant dosage accounts for purity and full bag purchase', () {
    final result = ChartCalculations.disinfectantProductAmount(
      areaAcres: 1,
      depthFeet: 5,
      chlorinePercentage: 30,
      targetPpm: 25,
    );
    expect(result.waterLitres, closeTo(6167409.2, 1e-7));
    expect(result.activeChlorineKg, closeTo(154.18523, 1e-9));
    expect(result.productKg, closeTo(513.9507666667, 1e-9));
    expect(result.bagsRequired, closeTo(20.5580306667, 1e-9));
    expect(result.fullBagsToPurchase, 21);

    final pure = ChartCalculations.disinfectantProductAmount(
      areaAcres: 1,
      depthFeet: 1,
      chlorinePercentage: 100,
      targetPpm: 1,
    );
    expect(pure.productKg, pure.activeChlorineKg);
    expect(
      () => ChartCalculations.disinfectantProductAmount(
        areaAcres: 1,
        depthFeet: 5,
        chlorinePercentage: 101,
        targetPpm: 25,
      ),
      throwsFormatException,
    );
  });
  test('invalid values and unsupported count ranges fail explicitly', () {
    for (final count in [
      0.0,
      -50.0,
      double.nan,
      double.infinity,
      19.9,
      334.0,
    ]) {
      expect(
        () => FeedingChart.forCount(Species.tiger, count),
        throwsFormatException,
      );
    }
    for (final value in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        () => ChartCalculations.dailyFeed(Species.tiger, 50, value),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.biomass(Species.tiger, 50, value),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.density(Species.tiger, value, 100000),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.density(
          Species.vannamei,
          1,
          100000,
          depthMeters: value,
        ),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.survivalPercent(80000, value),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.productAmount(value, 5, 25),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.productAmount(1, value, 25),
        throwsFormatException,
      );
      expect(
        () => ChartCalculations.productAmount(1, 5, value),
        throwsFormatException,
      );
    }
  });
}
