/// Pure calculation helpers shared by screens and tests.
///
/// Biological percentages are intentionally supplied by the caller because the
/// production values are versioned in the backend and require domain approval.
abstract final class PondCalculations {
  static const insightsStartDoc = 15;

  static double averageBodyWeightFromCount(double countPerKg) {
    if (!countPerKg.isFinite || countPerKg <= 0) {
      throw ArgumentError.value(countPerKg, 'countPerKg', 'Must be positive');
    }
    return 1000 / countPerKg;
  }

  static double biomassKg({
    required double population,
    required double averageBodyWeightG,
  }) {
    if (!population.isFinite || population < 0) {
      throw ArgumentError.value(
        population,
        'population',
        'Must be non-negative',
      );
    }
    if (!averageBodyWeightG.isFinite || averageBodyWeightG <= 0) {
      throw ArgumentError.value(
        averageBodyWeightG,
        'averageBodyWeightG',
        'Must be positive',
      );
    }
    return population * averageBodyWeightG / 1000;
  }

  static double recommendedFeedKg({
    required double biomassKg,
    required double? approvedFeedPercent,
  }) {
    if (!biomassKg.isFinite || biomassKg < 0) {
      throw ArgumentError.value(biomassKg, 'biomassKg', 'Must be non-negative');
    }
    if (approvedFeedPercent == null) {
      throw StateError('Approved feed rule required');
    }
    if (!approvedFeedPercent.isFinite ||
        approvedFeedPercent <= 0 ||
        approvedFeedPercent > 100) {
      throw ArgumentError.value(
        approvedFeedPercent,
        'approvedFeedPercent',
        'Must be between 0 and 100',
      );
    }
    return biomassKg * approvedFeedPercent / 100;
  }

  static double estimatedBiomassFromFeed({
    required double averageDailyFeedKg,
    required double? approvedFeedPercent,
  }) {
    if (!averageDailyFeedKg.isFinite || averageDailyFeedKg <= 0) {
      throw ArgumentError.value(
        averageDailyFeedKg,
        'averageDailyFeedKg',
        'Must be positive',
      );
    }
    if (approvedFeedPercent == null) {
      throw StateError('Approved feed rule required');
    }
    if (!approvedFeedPercent.isFinite ||
        approvedFeedPercent <= 0 ||
        approvedFeedPercent > 100) {
      throw ArgumentError.value(
        approvedFeedPercent,
        'approvedFeedPercent',
        'Must be between 0 and 100',
      );
    }
    return averageDailyFeedKg / (approvedFeedPercent / 100);
  }

  static int estimatedPopulationFromBiomass({
    required double biomassKg,
    required double averageBodyWeightG,
  }) {
    if (!biomassKg.isFinite || biomassKg < 0) {
      throw ArgumentError.value(biomassKg, 'biomassKg', 'Must be non-negative');
    }
    if (!averageBodyWeightG.isFinite || averageBodyWeightG <= 0) {
      throw ArgumentError.value(
        averageBodyWeightG,
        'averageBodyWeightG',
        'Must be positive',
      );
    }
    return (biomassKg * 1000 / averageBodyWeightG).round();
  }
}
