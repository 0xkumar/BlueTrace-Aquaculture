import 'calculations.dart';

/// A dated feed amount. Several sessions on one day are summed before averaging.
class DailyPondFeed {
  const DailyPondFeed({
    required this.date,
    required this.kilograms,
    this.fasting = false,
  });

  final DateTime date;
  final double kilograms;

  /// An explicitly recorded zero-feed day. An absent date is unknown.
  final bool fasting;
}

class PondEconomicsResult {
  const PondEconomicsResult({
    required this.averageDailyFeedKg,
    required this.biomassKg,
    required this.pricePerKg,
    required this.pondValueRupees,
    required this.baseExpensesRupees,
    required this.otherManualExpensesRupees,
    required this.totalExpensesRupees,
    required this.realizedHarvestRevenueRupees,
    required this.totalReturnRupees,
    required this.projectedProfitRupees,
    required this.countIsStale,
    required this.warning,
    required this.recordedFeedDays,
    required this.missingFeedDays,
    required this.feedCoverageWarning,
  });

  /// Mean of recorded days among today and the preceding two calendar days.
  final double? averageDailyFeedKg;
  final int recordedFeedDays, missingFeedDays;
  final String? feedCoverageWarning;
  final double? biomassKg;
  final double? pricePerKg;

  /// Estimated value of shrimp still in the pond.
  final double? pondValueRupees;
  final double baseExpensesRupees;
  final double otherManualExpensesRupees;
  final double totalExpensesRupees;
  final double realizedHarvestRevenueRupees;

  /// Harvest receipts plus the value of shrimp still in the pond.
  final double? totalReturnRupees;
  final double? projectedProfitRupees;
  final bool countIsStale;
  final String? warning;

  bool? get isProfit =>
      projectedProfitRupees == null ? null : projectedProfitRupees! > 0;

  bool? get isBreakEven =>
      projectedProfitRupees == null ? null : projectedProfitRupees == 0;
}

/// Farmer-facing pond valuation. Biological feed percentages are supplied by
/// the current approved feed rule, rather than invented by this calculator.
abstract final class PondEconomics {
  static const staleCountAfterDays = 7;
  static const staleCountWarning =
      'Update the Current Shrimp Count For Accurate Economics';
  static const feedCoverageWarning =
      'Some of the past 3 days have no feed or fasting record. '
      'The estimate uses recorded days only.';

  /// Count-price policy set by the pond owner:
  /// * counts above 200 have no price or standing valuation;
  /// * an exact published count up to 200 uses its own rate;
  /// * otherwise, below 100, for up to three counts
  ///   above a lower anchor deduct ₹5/count, floored at the next anchor's rate;
  ///   after three counts, use the next anchor's rate;
  /// * above 100 and below 160, subtract ₹1 per count from the 100-count price;
  /// * at 160 through 200, use the 200-count price.
  ///
  /// Returns null when the required price anchor is unavailable.
  static double? priceForCount({
    required double countPerKg,
    required Map<double, double> countPrices,
  }) => priceQuoteForCount(
    countPerKg: countPerKg,
    countPrices: countPrices,
  )?.pricePerKg;

  /// The anchor identifies the published date/market behind the chosen price.
  /// Both valuation and its source metadata must follow the same rule.
  static ({double pricePerKg, double anchorCount})? priceQuoteForCount({
    required double countPerKg,
    required Map<double, double> countPrices,
  }) {
    if (!countPerKg.isFinite || countPerKg <= 0 || countPerKg > 200) {
      return null;
    }
    for (final entry in countPrices.entries) {
      if (!entry.key.isFinite ||
          entry.key <= 0 ||
          !entry.value.isFinite ||
          entry.value < 0) {
        throw ArgumentError.value(countPrices, 'countPrices', 'Invalid price');
      }
    }
    final exact = countPrices[countPerKg];
    if (exact != null) return (pricePerKg: exact, anchorCount: countPerKg);
    if (countPerKg > 100 && countPerKg < 160) {
      final anchor = countPrices[100];
      if (anchor == null) return null;
      final price = anchor - (countPerKg - 100);
      return price < 0 ? null : (pricePerKg: _rupees(price), anchorCount: 100);
    }
    if (countPerKg >= 160) {
      final price = countPrices[200];
      return price == null ? null : (pricePerKg: price, anchorCount: 200);
    }
    double? lowerCount;
    double? upperCount;
    for (final anchor in countPrices.keys) {
      if (anchor < countPerKg && (lowerCount == null || anchor > lowerCount)) {
        lowerCount = anchor;
      }
      if (anchor <= 100 &&
          anchor > countPerKg &&
          (upperCount == null || anchor < upperCount)) {
        upperCount = anchor;
      }
    }
    if (lowerCount == null || upperCount == null) return null;
    final upperPrice = countPrices[upperCount]!;
    final extraCounts = countPerKg - lowerCount;
    final reducedPrice = _rupees(countPrices[lowerCount]! - extraCounts * 5);
    if (extraCounts > 3 || reducedPrice <= upperPrice) {
      return (pricePerKg: upperPrice, anchorCount: upperCount);
    }
    return (pricePerKg: reducedPrice, anchorCount: lowerCount);
  }

  /// Missing dates are omitted from the denominator. An explicit fasting day
  /// counts as zero. Returns null if none of the three dates is recorded.
  static double? averageRecentDailyFeedKg({
    required DateTime today,
    required List<DailyPondFeed> feedEntries,
  }) => _feedWindow(today: today, feedEntries: feedEntries).averageKg;

  static ({double? averageKg, int recordedDays}) _feedWindow({
    required DateTime today,
    required List<DailyPondFeed> feedEntries,
  }) {
    final todayDay = _day(today);
    final oldestDay = todayDay.subtract(const Duration(days: 2));
    final dailyKg = <DateTime, double>{};
    final fastingDays = <DateTime>{};
    for (final feed in feedEntries) {
      if (!feed.kilograms.isFinite || feed.kilograms < 0) {
        throw ArgumentError.value(
          feed.kilograms,
          'feedEntries',
          'Feed must be non-negative',
        );
      }
      final date = _day(feed.date);
      if (date.isBefore(oldestDay) || date.isAfter(todayDay)) continue;
      if (feed.fasting) {
        if (feed.kilograms > 0 || (dailyKg[date] ?? 0) > 0) {
          throw ArgumentError.value(
            feed.kilograms,
            'feedEntries',
            'A fasting day cannot contain feed',
          );
        }
        fastingDays.add(date);
      } else if (fastingDays.contains(date) && feed.kilograms > 0) {
        throw ArgumentError.value(
          feed.kilograms,
          'feedEntries',
          'A fasting day cannot contain feed',
        );
      }
      dailyKg.update(
        date,
        (value) => value + feed.kilograms,
        ifAbsent: () => feed.kilograms,
      );
    }
    if (dailyKg.isEmpty) return (averageKg: null, recordedDays: 0);
    final totalKg = dailyKg.values.fold<double>(0, (sum, kg) => sum + kg);
    return (averageKg: totalKg / dailyKg.length, recordedDays: dailyKg.length);
  }

  static PondEconomicsResult calculate({
    required DateTime today,
    required double? latestCountPerKg,
    required DateTime? latestCountDate,
    required List<DailyPondFeed> recentDailyFeed,
    required Map<double, double> countPrices,
    required double? approvedFeedPercent,
    required double seedAndTransportRupees,
    required double totalFeedCostRupees,
    required double applicationExpensesRupees,
    required double realizedHarvestRevenueRupees,
    double otherManualExpensesRupees = 0,
    bool isCropClosed = false,
  }) {
    for (final expense in <String, double>{
      'seedAndTransportRupees': seedAndTransportRupees,
      'totalFeedCostRupees': totalFeedCostRupees,
      'applicationExpensesRupees': applicationExpensesRupees,
      'otherManualExpensesRupees': otherManualExpensesRupees,
      'realizedHarvestRevenueRupees': realizedHarvestRevenueRupees,
    }.entries) {
      if (!expense.value.isFinite || expense.value < 0) {
        throw ArgumentError.value(
          expense.value,
          expense.key,
          'Must be non-negative',
        );
      }
    }
    final baseExpenses = _rupees(
      seedAndTransportRupees +
          totalFeedCostRupees +
          applicationExpensesRupees +
          otherManualExpensesRupees,
    );
    final totalExpenses = baseExpenses;
    final harvestRevenue = _rupees(realizedHarvestRevenueRupees);
    final feedWindow = _feedWindow(today: today, feedEntries: recentDailyFeed);
    final feedKg = feedWindow.averageKg;
    final count = latestCountPerKg;
    final countDate = latestCountDate;
    final countAgeDays = countDate == null
        ? null
        : _day(today).difference(_day(countDate)).inDays;
    final countIsStale =
        countAgeDays != null && countAgeDays > staleCountAfterDays;
    final price = count == null
        ? null
        : priceForCount(countPerKg: count, countPrices: countPrices);
    double? biomass;
    if (!isCropClosed &&
        count != null &&
        count.isFinite &&
        count > 0 &&
        feedKg != null &&
        feedKg > 0 &&
        approvedFeedPercent != null) {
      biomass = PondCalculations.estimatedBiomassFromFeed(
        averageDailyFeedKg: feedKg,
        approvedFeedPercent: approvedFeedPercent,
      );
    }
    final pondValue = isCropClosed
        ? 0.0
        : biomass == null || price == null
        ? null
        : _rupees(biomass * price);
    final totalReturn = pondValue == null
        ? null
        : _rupees(pondValue + harvestRevenue);
    final profit = totalReturn == null
        ? null
        : _rupees(totalReturn - totalExpenses);

    return PondEconomicsResult(
      averageDailyFeedKg: feedKg,
      biomassKg: biomass,
      pricePerKg: price,
      pondValueRupees: pondValue,
      baseExpensesRupees: baseExpenses,
      otherManualExpensesRupees: _rupees(otherManualExpensesRupees),
      totalExpensesRupees: totalExpenses,
      realizedHarvestRevenueRupees: harvestRevenue,
      totalReturnRupees: totalReturn,
      projectedProfitRupees: profit,
      countIsStale: countIsStale,
      warning: countIsStale ? staleCountWarning : null,
      recordedFeedDays: feedWindow.recordedDays,
      missingFeedDays: 3 - feedWindow.recordedDays,
      feedCoverageWarning: feedWindow.recordedDays < 3
          ? PondEconomics.feedCoverageWarning
          : null,
    );
  }

  static DateTime _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  static double _rupees(double amount) => (amount * 100).round() / 100;
}
