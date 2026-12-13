/// Daily total blind feed calculated from the owner's 25,000-shrimp schedule.
/// These values are for a whole day, rather than for each feeding session.
class BlindFeedResult {
  const BlindFeedResult({
    required this.totalShrimp,
    required this.doc,
    required this.baseFeedGrams,
    required this.totalFeedGrams,
    required this.totalFeedKg,
    required this.week,
    required this.isStockingDay,
    required this.extrapolated,
  });

  final int totalShrimp;
  final int doc;
  final int baseFeedGrams;
  final int totalFeedGrams;
  final double totalFeedKg;
  final int week;
  final bool isStockingDay;
  final bool extrapolated;
}

abstract final class BlindFeedCalculator {
  static const baseShrimpCount = 25000;
  static const lastInsightsDoc = 25;

  /// Pond insights shows this schedule through DOC 25 inclusive.
  static BlindFeedResult? forInsights({
    required int totalShrimp,
    required int doc,
  }) => totalShrimp <= 0 || doc < 0 || doc > lastInsightsDoc
      ? null
      : calculate(totalShrimp: totalShrimp, doc: doc);

  /// Array index is DOC. DOC 0 is the stocking day.
  static const dailyFeedGramsFor25K = <int>[
    500,
    550,
    600,
    650,
    700,
    750,
    800,
    850,
    925,
    1000,
    1075,
    1150,
    1225,
    1300,
    1375,
    1475,
    1575,
    1675,
    1775,
    1875,
    1975,
    2075,
    2200,
    2325,
    2450,
    2575,
    2700,
    2825,
    2950,
    3100,
    3250,
    3400,
    3550,
    3700,
    3850,
    4000,
  ];

  static BlindFeedResult calculate({
    required num totalShrimp,
    required num doc,
  }) {
    if (!totalShrimp.isFinite) {
      throw const FormatException('Total shrimp must be a valid number.');
    }
    if (totalShrimp != totalShrimp.truncateToDouble()) {
      throw const FormatException('Total shrimp must be a whole number.');
    }
    if (totalShrimp <= 0) {
      throw const FormatException('Total shrimp must be greater than 0.');
    }
    if (!doc.isFinite) {
      throw const FormatException('DOC must be a valid number.');
    }
    if (doc != doc.truncateToDouble()) {
      throw const FormatException('DOC must be a whole number.');
    }
    if (doc < 0 || doc > 35) {
      throw const FormatException(
        'Blind feeding calculator supports DOC 0 through DOC 35.',
      );
    }

    final shrimp = totalShrimp.toInt();
    // Avoid silently clamping an enormous floating-point input to Dart's
    // maximum integer. Normal farm populations are far below this limit.
    if (shrimp != totalShrimp) {
      throw const FormatException('Total shrimp is too large to calculate.');
    }
    final cultureDay = doc.toInt();
    final baseGrams = dailyFeedGramsFor25K[cultureDay];
    final rawGrams = baseGrams * (shrimp / baseShrimpCount);
    // The source spec uses Math.round. Positive values in Dart round the
    // same way, including a half gram rounding up to the next whole gram.
    final grams = rawGrams.round();
    return BlindFeedResult(
      totalShrimp: shrimp,
      doc: cultureDay,
      baseFeedGrams: baseGrams,
      totalFeedGrams: grams,
      totalFeedKg: grams / 1000,
      week: cultureDay == 0 ? 0 : (cultureDay / 7).ceil(),
      isStockingDay: cultureDay == 0,
      extrapolated: shrimp < 25000 || shrimp > 500000,
    );
  }
}
