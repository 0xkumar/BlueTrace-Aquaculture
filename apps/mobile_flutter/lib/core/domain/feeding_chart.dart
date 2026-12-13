import '../models/models.dart';

/// Transcribed from the owner's two “Feeding chart Per 1 Lakh” images,
/// supplied 2026-09-20. These are calculator references, not server rule rows.
class FeedingChartRow {
  const FeedingChartRow(
    this.abw,
    this.count,
    this.percent,
    this.feedPerLakh,
    this.trayGramsPerKg,
    this.code,
    this.alternateCode,
  );
  final double abw, count, percent, feedPerLakh;
  final int trayGramsPerKg;
  final String code;
  final String? alternateCode;
}

class FeedingRate {
  const FeedingRate(this.abw, this.percent, this.lower, this.upper);
  final double abw, percent;
  final FeedingChartRow lower, upper;
  bool get interpolated => lower != upper;
}

class DisinfectantProductCalculation {
  const DisinfectantProductCalculation({
    required this.waterLitres,
    required this.activeChlorineKg,
    required this.productKg,
    required this.bagsRequired,
    required this.fullBagsToPurchase,
  });

  final double waterLitres;
  final double activeChlorineKg;
  final double productKg;
  final double bagsRequired;
  final int fullBagsToPurchase;
}

abstract final class FeedingChart {
  static const version = 'owner-charts-2026-09-20';
  static final tiger = _rows(Species.tiger);
  static final vannamei = _rows(Species.vannamei);
  static List<FeedingChartRow> rows(Species species) =>
      species == Species.tiger ? tiger : vannamei;

  static FeedingRate forCount(Species species, double count) {
    if (!count.isFinite || count < 20 || count > 333.3) {
      throw const FormatException(
        'Enter a count from 20 to 333.3 shrimp/kg (the chart covers 3–50 g).',
      );
    }
    final chart = rows(species);
    // Printed counts are rounded to one decimal. Preserve their exact row:
    // e.g. 41.7 shrimp/kg means the supplied 24 g row, not an adjacent rate.
    for (final row in chart) {
      if ((row.count - count).abs() < 1e-8) {
        return FeedingRate(row.abw, row.percent, row, row);
      }
    }
    final abw = 1000 / count;
    for (var i = 0; i < chart.length - 1; i++) {
      final low = chart[i], high = chart[i + 1];
      if ((abw - low.abw).abs() < 1e-8) {
        return FeedingRate(low.abw, low.percent, low, low);
      }
      if (abw > low.abw && abw < high.abw) {
        return FeedingRate(
          abw,
          low.percent + (high.percent - low.percent) * (abw - low.abw),
          low,
          high,
        );
      }
    }
    final last = chart.last;
    return FeedingRate(last.abw, last.percent, last, last);
  }

  static List<FeedingChartRow> _rows(Species species) => List.unmodifiable(
    _data.trim().split('\n').map((line) {
      final v = line.trim().split(RegExp(r'\s+'));
      final tiger = species == Species.tiger;
      return FeedingChartRow(
        double.parse(v[0]),
        double.parse(v[1]),
        double.parse(v[tiger ? 2 : 6]),
        double.parse(v[tiger ? 3 : 7]),
        int.parse(v[4]),
        v[tiger ? 5 : 8],
        tiger ? null : v[9],
      );
    }),
  );

  // ABW count Tiger% TigerKg/day tray(g/kg) TigerCode Vannamei% VannameiKg/day Code(V) Code(T)
  static const _data = '''
3 333.3 5 15.0 1 3P 4.7 14.1 3P 3P
4 250.0 4.9 19.6 2 3P 4 16.0 3P 3P
5 200.0 4.8 24.0 3 3SP 3.9 19.5 3P 3SP
6 166.7 4.7 28.2 4 3SP 3.8 22.8 3P 3SP
7 142.9 4.5 31.5 4 3SP 3.7 25.9 3P 3SP
8 125.0 4.5 36.0 5 3SP 3.6 28.8 3P 3SP
9 111.1 4.2 37.8 6 3SP+ 3.5 31.5 3SP 3SP+
10 100.0 4.1 41.0 6 3SP+ 3.3 33.0 3SP 3SP+
11 90.9 4 44.0 7 3SP+ 3.2 35.2 3SP 3SP+
12 83.3 3.9 46.8 7 3SP+ 3.1 37.2 3SP 3SP+
13 76.9 3.8 49.4 7 3SP+ 3.1 40.3 3SP 3SP+
14 71.4 3.6 50.4 7 3M 3 42.0 3SP+ 3M
15 66.7 3.5 52.5 8 3M 3 45.0 3SP+ 3M
16 62.5 3.3 52.8 8 3M 2.9 46.4 3SP+ 3M
17 58.8 3.2 54.4 9 3M 2.9 49.3 3SP+ 3M
18 55.6 3.1 55.8 9 3M 2.8 50.4 3SP+ 3M
19 52.6 3 57.0 9 3M 2.8 53.2 3SP+ 3M
20 50.0 2.9 58.0 10 3M 2.7 54.0 3SP+ 3M
21 47.6 2.8 58.8 10 3M 2.7 56.7 3M 3M
22 45.5 2.8 61.6 10 3M 2.6 57.2 3M 3M
23 43.5 2.7 62.1 10 3M 2.6 59.8 3M 3M
24 41.7 2.7 64.8 11 3M 2.6 62.4 3M 3M
25 40.0 2.7 67.5 11 3M 2.5 62.5 3M 3M
26 38.5 2.6 67.6 11 3M 2.5 65.0 3M 3M
27 37.0 2.6 70.2 11 3L 2.4 64.8 3M 3L
28 35.7 2.6 72.8 11 3L 2.3 64.4 3M 3L
29 34.5 2.5 72.5 11 3L 2.2 63.8 3M 3L
30 33.3 2.5 75.0 12 3L 2.2 66.0 3M 3L
31 32.3 2.5 77.5 12 3L 2.1 65.1 3M 3L
32 31.3 2.4 76.8 12 3L 2.1 67.2 3M 3L
33 30.3 2.4 79.2 12 3L 2.1 69.3 3M 3L
34 29.4 2.4 81.6 12 3L 2 68.0 3M 3L
35 28.6 2.3 80.5 12 3L 2 70.0 3L 3L
36 27.8 2.3 82.8 12 3L 1.9 68.4 3L 3L
37 27.0 2.3 85.1 12 3L 1.9 70.3 3L 3L
38 26.3 2.2 83.6 12 3L 1.8 68.4 3L 3L
39 25.6 2.2 85.8 12 3L 1.8 70.2 3L 3L
40 25.0 2.1 84.0 12 3L 1.75 70.0 3L 3L
41 24.4 2.1 86.1 12 4 1.75 71.8 4 4
42 23.8 2.1 88.2 12 4 1.7 71.4 4 4
43 23.3 2.1 90.3 12 4 1.7 73.1 4 4
44 22.7 2.05 90.2 12 4 1.6 70.4 4 4
45 22.2 2.05 92.3 12 4 1.6 72.0 4 4
46 21.7 2 92.0 12 4 1.6 73.6 4 4
47 21.3 2 94.0 12 4 1.5 70.5 4 4
48 20.8 2 96.0 12 4 1.5 72.0 4 4
49 20.4 2 98.0 12 4 1.5 73.5 4 4
50 20.0 2 100.0 12 4 1.5 75.0 4 4
''';
}

abstract final class ChartCalculations {
  static const squareMetersPerAcre = 4046.8564224;
  static const metersPerFoot = 0.3048;
  static const litersPerCubicMeter = 1000.0;
  static const litresPerAcreFoot = 1233481.84;
  static double _positive(double value, String label) {
    if (!value.isFinite || value <= 0) {
      throw FormatException('$label must be greater than zero.');
    }
    return value;
  }

  static double dailyFeed(Species species, double count, double survivors) {
    final rate = FeedingChart.forCount(species, count);
    return _positive(survivors, 'Surviving shrimp') *
        rate.abw /
        1000 *
        rate.percent /
        100;
  }

  static double biomass(Species species, double count, double feed) =>
      _positive(feed, 'Daily feed') /
      (FeedingChart.forCount(species, count).percent / 100);

  static double survivors(Species species, double count, double feed) =>
      biomass(species, count, feed) *
      1000 /
      FeedingChart.forCount(species, count).abw;

  static double survivalPercent(double survivors, double stocked) =>
      _positive(survivors, 'Surviving shrimp') /
      _positive(stocked, 'Total PL stocked') *
      100;

  static double pondWaterVolumeLiters(double acres, double depthFeet) =>
      _positive(acres, 'Pond area') *
      squareMetersPerAcre *
      _positive(depthFeet, 'Water level') *
      metersPerFoot *
      litersPerCubicMeter;

  /// Calculates product quantity from a dosage in parts per million.
  ///
  /// The numeric result is kilograms for a solid dosage (mg/L) or litres for
  /// a liquid dosage (litres per million litres), matching the product unit
  /// selected by the user.
  static double productAmount(
    double acres,
    double depthFeet,
    double dosagePpm,
  ) =>
      pondWaterVolumeLiters(acres, depthFeet) *
      _positive(dosagePpm, 'Dosage') /
      1000000;

  static DisinfectantProductCalculation disinfectantProductAmount({
    required double areaAcres,
    required double depthFeet,
    required double chlorinePercentage,
    required double targetPpm,
    double bagSizeKg = 25,
  }) {
    final area = _positive(areaAcres, 'Pond area');
    final depth = _positive(depthFeet, 'Water level');
    final chlorine = _positive(chlorinePercentage, 'Chlorine percentage');
    final target = _positive(targetPpm, 'Target dosage');
    final bagSize = _positive(bagSizeKg, 'Bag size');
    if (chlorine > 100) {
      throw const FormatException('Chlorine percentage must be 100 or less.');
    }

    final waterLitres = area * depth * litresPerAcreFoot;
    final activeChlorineKg = waterLitres * target / 1000000;
    final productKg = activeChlorineKg / (chlorine / 100);
    final bagsRequired = productKg / bagSize;
    return DisinfectantProductCalculation(
      waterLitres: waterLitres,
      activeChlorineKg: activeChlorineKg,
      productKg: productKg,
      bagsRequired: bagsRequired,
      fullBagsToPurchase: bagsRequired.ceil(),
    );
  }

  static double density(
    Species species,
    double acres,
    double population, {
    double? depthMeters,
  }) {
    final area = _positive(acres, 'Pond area') * squareMetersPerAcre;
    final volume = species == Species.vannamei
        ? area * _positive(depthMeters ?? 0, 'Average water depth')
        : area;
    return _positive(population, 'Shrimp population') / volume;
  }
}
