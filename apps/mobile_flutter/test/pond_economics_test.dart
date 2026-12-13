import 'package:aqualedger_mobile/core/domain/pond_economics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final prices = <double, double>{
    20: 650,
    25: 550,
    30: 485,
    40: 445,
    50: 380,
    60: 360,
    70: 340,
    80: 310,
    90: 285,
    100: 275,
    200: 155,
  };
  final today = DateTime(2026, 10, 3);

  double? price(double count, [Map<double, double>? anchors]) =>
      PondEconomics.priceForCount(
        countPerKg: count,
        countPrices: anchors ?? prices,
      );

  test(
    'count pricing deducts 5 for up to three counts and switches to 200 at 160',
    () {
      expect(price(20), 650);
      expect(price(27), 540);
      expect(price(35), 445);
      expect(price(50), 380);
      expect(price(60), 360);
      expect(price(61), 355);
      expect(price(62), 350);
      expect(price(63), 345);
      expect(price(63.01), 340);
      expect(price(64), 340);
      expect(price(69.99), 340);
      expect(price(70), 340);
      expect(price(99.9), 275);
      expect(price(100), 275);
      expect(price(110), 265);
      expect(price(159.5), 215.5);
      expect(price(160), 155);
      expect(price(160.01), 155);
      expect(price(170), 155);
      expect(price(190), 155);
      expect(price(200), 155);
      expect(price(19), isNull);
      expect(price(201), isNull);
    },
  );

  test(
    'published counts up to 200 override fallback bands and missing prices stay unavailable',
    () {
      expect(price(110, {100: 275, 110: 500, 200: 155}), 500);
      expect(price(170, {100: 275, 170: 500, 200: 155}), 500);
      expect(price(110, {110: 500}), 500);
      expect(price(170, {170: 500}), 500);
      expect(price(110, {200: 155}), isNull);
      expect(price(170, {100: 275}), isNull);
      expect(price(160, {100: 50}), isNull);
      expect(price(159.99, {100: 50}), isNull);
      expect(price(120, {100: 280, 200: 155}), 260);
      expect(price(62, {60: 360}), isNull);
      expect(price(99, {90: 285, 200: 155}), isNull);
    },
  );

  test(
    'above 200 count has no price even when Admin published an exact rate',
    () {
      for (final count in [200.01, 201.0, 250.0, 300.0]) {
        expect(price(count, {200: 155, count: 500}), isNull);
        expect(
          PondEconomics.priceQuoteForCount(
            countPerKg: count,
            countPrices: {200: 155, count: 500},
          ),
          isNull,
        );
      }
      expect(price(200, {200: 155}), 155);
    },
  );

  test(
    'exact count metadata follows the actual published rate in every band',
    () {
      for (final count in [50.0, 110.0, 160.0, 170.0, 199.5, 200.0]) {
        final quote = PondEconomics.priceQuoteForCount(
          countPerKg: count,
          countPrices: {100: 275, 200: 155, count: 500},
        );
        expect(quote?.pricePerKg, 500);
        expect(quote?.anchorCount, count);
      }
    },
  );

  test(
    'above 200 count retains biomass but has no price or standing value',
    () {
      final result = PondEconomics.calculate(
        today: today,
        latestCountPerKg: 250,
        latestCountDate: today,
        recentDailyFeed: [DailyPondFeed(date: today, kilograms: 30)],
        countPrices: {200: 155, 250: 500},
        approvedFeedPercent: 3,
        seedAndTransportRupees: 100,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
      );
      expect(result.biomassKg, 1000);
      expect(result.pricePerKg, isNull);
      expect(result.pondValueRupees, isNull);
      expect(result.totalReturnRupees, isNull);
      expect(result.projectedProfitRupees, isNull);
    },
  );

  test(
    'User examples clamp early or switch after exactly three extra counts',
    () {
      final closeRates = {90.0: 280.0, 100.0: 270.0};
      expect(price(90, closeRates), 280);
      expect(price(91, closeRates), 275);
      expect(price(91.99, closeRates), 270.05);
      for (final count in [92.0, 93.0, 94.0, 99.0, 100.0]) {
        expect(price(count, closeRates), 270);
      }
      final wideRates = {40.0: 400.0, 50.0: 350.0};
      expect(price(40, wideRates), 400);
      expect(price(41, wideRates), 395);
      expect(price(42, wideRates), 390);
      expect(price(43, wideRates), 385);
      for (final count in [43.01, 44.0, 49.0, 50.0]) {
        expect(price(count, wideRates), 350);
      }
      expect(
        PondEconomics.priceQuoteForCount(
          countPerKg: 43,
          countPrices: wideRates,
        )?.anchorCount,
        40,
      );
      expect(
        PondEconomics.priceQuoteForCount(
          countPerKg: 44,
          countPrices: wideRates,
        )?.anchorCount,
        50,
      );
      expect(
        PondEconomics.priceQuoteForCount(
          countPerKg: 92,
          countPrices: closeRates,
        )?.anchorCount,
        100,
      );
    },
  );

  test(
    'feed window sums sessions and omits missing dates from denominator',
    () {
      final feed = <DailyPondFeed>[
        DailyPondFeed(date: DateTime(2026, 10, 3), kilograms: 40),
        DailyPondFeed(date: DateTime(2026, 10, 3), kilograms: 20),
        DailyPondFeed(date: DateTime(2026, 10, 1), kilograms: 0, fasting: true),
        DailyPondFeed(date: DateTime(2026, 9, 30), kilograms: 100),
        DailyPondFeed(date: DateTime(2026, 10, 4), kilograms: 100),
      ];
      expect(
        PondEconomics.averageRecentDailyFeedKg(today: today, feedEntries: feed),
        30,
      );
      expect(
        PondEconomics.averageRecentDailyFeedKg(
          today: today,
          feedEntries: [DailyPondFeed(date: today, kilograms: 60)],
        ),
        60,
      );
      expect(
        PondEconomics.averageRecentDailyFeedKg(
          today: today,
          feedEntries: const [],
        ),
        isNull,
      );
    },
  );

  test(
    'partial harvest, all expenses, and stale count produce live profit',
    () {
      final result = PondEconomics.calculate(
        today: today,
        latestCountPerKg: 50,
        latestCountDate: DateTime(2026, 9, 25),
        recentDailyFeed: [
          DailyPondFeed(date: today, kilograms: 60),
          DailyPondFeed(date: DateTime(2026, 10, 2), kilograms: 10),
          DailyPondFeed(date: DateTime(2026, 10, 2), kilograms: 20),
          DailyPondFeed(
            date: DateTime(2026, 10, 1),
            kilograms: 0,
            fasting: true,
          ),
        ],
        countPrices: prices,
        approvedFeedPercent: 3,
        seedAndTransportRupees: 100000,
        totalFeedCostRupees: 50000,
        applicationExpensesRupees: 10000,
        otherManualExpensesRupees: 5000,
        realizedHarvestRevenueRupees: 50000,
      );
      expect(result.averageDailyFeedKg, 30);
      expect(result.recordedFeedDays, 3);
      expect(result.missingFeedDays, 0);
      expect(result.feedCoverageWarning, isNull);
      expect(result.biomassKg, 1000);
      expect(result.pricePerKg, 380);
      expect(result.pondValueRupees, 380000);
      expect(result.baseExpensesRupees, 165000);
      expect(result.otherManualExpensesRupees, 5000);
      expect(result.totalExpensesRupees, 165000);
      expect(result.realizedHarvestRevenueRupees, 50000);
      expect(result.totalReturnRupees, 430000);
      expect(result.projectedProfitRupees, 265000);
      expect(result.isProfit, isTrue);
      expect(result.countIsStale, isTrue);
      expect(result.warning, PondEconomics.staleCountWarning);
    },
  );

  test(
    'seven-day count is current; a missing feed day gives a coverage warning',
    () {
      final result = PondEconomics.calculate(
        today: today,
        latestCountPerKg: 50,
        latestCountDate: DateTime(2026, 9, 26),
        recentDailyFeed: [DailyPondFeed(date: today, kilograms: 30)],
        countPrices: prices,
        approvedFeedPercent: 3,
        seedAndTransportRupees: 100,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
      );
      expect(result.countIsStale, isFalse);
      expect(result.warning, isNull);
      expect(result.recordedFeedDays, 1);
      expect(result.missingFeedDays, 2);
      expect(result.feedCoverageWarning, isNotNull);
      expect(result.averageDailyFeedKg, 30);
      expect(result.pondValueRupees, 380000);
    },
  );

  test(
    'missing feed, price, or approved rule leaves projection unavailable',
    () {
      PondEconomicsResult calculate({
        required List<DailyPondFeed> feed,
        required Map<double, double> anchors,
        required double? percent,
      }) => PondEconomics.calculate(
        today: today,
        latestCountPerKg: 50,
        latestCountDate: today,
        recentDailyFeed: feed,
        countPrices: anchors,
        approvedFeedPercent: percent,
        seedAndTransportRupees: 100,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
      );
      final noFeed = calculate(feed: [], anchors: prices, percent: 3);
      expect(noFeed.averageDailyFeedKg, isNull);
      expect(noFeed.pondValueRupees, isNull);
      expect(noFeed.projectedProfitRupees, isNull);
      expect(noFeed.recordedFeedDays, 0);
      expect(noFeed.feedCoverageWarning, isNotNull);
      final fasting = calculate(
        feed: [DailyPondFeed(date: today, kilograms: 0, fasting: true)],
        anchors: prices,
        percent: 3,
      );
      expect(fasting.averageDailyFeedKg, 0);
      expect(fasting.pondValueRupees, isNull);
      expect(
        calculate(
          feed: [DailyPondFeed(date: today, kilograms: 30)],
          anchors: const {},
          percent: 3,
        ).pondValueRupees,
        isNull,
      );
      expect(
        calculate(
          feed: [DailyPondFeed(date: today, kilograms: 30)],
          anchors: prices,
          percent: null,
        ).pondValueRupees,
        isNull,
      );
    },
  );

  test('closed crop uses realized revenue without a standing value', () {
    final result = PondEconomics.calculate(
      today: today,
      latestCountPerKg: null,
      latestCountDate: null,
      recentDailyFeed: const [],
      countPrices: const {},
      approvedFeedPercent: null,
      seedAndTransportRupees: 100,
      totalFeedCostRupees: 100,
      applicationExpensesRupees: 0,
      realizedHarvestRevenueRupees: 100,
      isCropClosed: true,
    );
    expect(result.pondValueRupees, 0);
    expect(result.totalExpensesRupees, 200);
    expect(result.projectedProfitRupees, -100);
    expect(result.isProfit, isFalse);
    expect(result.isBreakEven, isFalse);
  });

  test('zero projected result is break-even', () {
    final result = PondEconomics.calculate(
      today: today,
      latestCountPerKg: null,
      latestCountDate: null,
      recentDailyFeed: const [],
      countPrices: const {},
      approvedFeedPercent: null,
      seedAndTransportRupees: 100,
      totalFeedCostRupees: 0,
      applicationExpensesRupees: 0,
      realizedHarvestRevenueRupees: 100,
      isCropClosed: true,
    );
    expect(result.projectedProfitRupees, 0);
    expect(result.isProfit, isFalse);
    expect(result.isBreakEven, isTrue);
  });

  test('invalid feed and costs are rejected', () {
    expect(
      () => PondEconomics.averageRecentDailyFeedKg(
        today: today,
        feedEntries: [DailyPondFeed(date: today, kilograms: 5, fasting: true)],
      ),
      throwsArgumentError,
    );
    expect(
      () => PondEconomics.calculate(
        today: today,
        latestCountPerKg: 50,
        latestCountDate: today,
        recentDailyFeed: const [],
        countPrices: prices,
        approvedFeedPercent: 3,
        seedAndTransportRupees: 0,
        totalFeedCostRupees: 0,
        applicationExpensesRupees: 0,
        realizedHarvestRevenueRupees: 0,
        otherManualExpensesRupees: -1,
      ),
      throwsArgumentError,
    );
  });
}
