import 'package:aqualedger_mobile/core/domain/blind_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all DOC values reproduce the supplied daily schedule for 25000 PL', () {
    const expected = <int>[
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
    for (var doc = 0; doc <= 35; doc++) {
      final result = BlindFeedCalculator.calculate(
        totalShrimp: 25000,
        doc: doc,
      );
      expect(result.doc, doc);
      expect(result.totalShrimp, 25000);
      expect(result.baseFeedGrams, expected[doc], reason: 'DOC $doc');
      expect(result.totalFeedGrams, expected[doc], reason: 'DOC $doc');
      expect(result.totalFeedKg, expected[doc] / 1000);
      expect(result.extrapolated, isFalse);
    }
  });

  test('scales the daily total by stocked shrimp, not feeding sessions', () {
    final day23 = BlindFeedCalculator.calculate(totalShrimp: 100000, doc: 23);
    expect(day23.baseFeedGrams, 2325);
    expect(day23.totalFeedGrams, 9300);
    expect(day23.totalFeedKg, 9.3);
    expect(
      BlindFeedCalculator.calculate(totalShrimp: 500000, doc: 35).totalFeedKg,
      80,
    );
    expect(
      BlindFeedCalculator.calculate(totalShrimp: 12500, doc: 0).totalFeedKg,
      .25,
    );
  });

  test('rounds grams first including a half gram, then converts to kg', () {
    expect(
      BlindFeedCalculator.calculate(totalShrimp: 25, doc: 0).totalFeedGrams,
      1,
    );
    final belowHalf = BlindFeedCalculator.calculate(totalShrimp: 24, doc: 0);
    expect(belowHalf.totalFeedGrams, 0);
    expect(belowHalf.totalFeedKg, 0);
    final fractional = BlindFeedCalculator.calculate(
      totalShrimp: 25001,
      doc: 23,
    );
    expect(fractional.totalFeedGrams, 2325);
    expect(fractional.totalFeedKg, 2.325);
  });

  test('stocking day and week boundaries use DOC 0 through 35', () {
    final stocking = BlindFeedCalculator.calculate(totalShrimp: 25000, doc: 0);
    expect(stocking.week, 0);
    expect(stocking.isStockingDay, isTrue);
    const weeks = <int, int>{
      1: 1,
      7: 1,
      8: 2,
      14: 2,
      15: 3,
      28: 4,
      29: 5,
      35: 5,
    };
    for (final entry in weeks.entries) {
      final result = BlindFeedCalculator.calculate(
        totalShrimp: 25000,
        doc: entry.key,
      );
      expect(result.week, entry.value, reason: 'DOC ${entry.key}');
      expect(result.isStockingDay, isFalse);
    }
  });

  test('only populations outside 25000 through 500000 are extrapolated', () {
    for (final population in [1, 24999, 500001, 1000000]) {
      expect(
        BlindFeedCalculator.calculate(
          totalShrimp: population,
          doc: 15,
        ).extrapolated,
        isTrue,
      );
    }
    for (final population in [25000, 25001, 100000, 499999, 500000]) {
      expect(
        BlindFeedCalculator.calculate(
          totalShrimp: population,
          doc: 15,
        ).extrapolated,
        isFalse,
      );
    }
  });

  test('whole-number doubles are accepted', () {
    final result = BlindFeedCalculator.calculate(
      totalShrimp: 100000.0,
      doc: 23.0,
    );
    expect(result.totalShrimp, 100000);
    expect(result.doc, 23);
    expect(result.totalFeedKg, 9.3);
  });

  test('invalid stocked shrimp fail with a clear validation message', () {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: value, doc: 0),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Total shrimp must be a valid number.',
          ),
        ),
      );
    }
    for (final value in [0, -1, -25000]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: value, doc: 0),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Total shrimp must be greater than 0.',
          ),
        ),
      );
    }
    for (final value in [.5, 25000.5]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: value, doc: 0),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Total shrimp must be a whole number.',
          ),
        ),
      );
    }
    expect(
      () =>
          BlindFeedCalculator.calculate(totalShrimp: double.maxFinite, doc: 0),
      throwsFormatException,
    );
  });

  test('invalid DOC does not index the schedule or silently truncate', () {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: 25000, doc: value),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'DOC must be a valid number.',
          ),
        ),
      );
    }
    for (final value in [.5, 7.1, 35.5]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: 25000, doc: value),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'DOC must be a whole number.',
          ),
        ),
      );
    }
    for (final value in [-1, 36, 100]) {
      expect(
        () => BlindFeedCalculator.calculate(totalShrimp: 25000, doc: value),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Blind feeding calculator supports DOC 0 through DOC 35.',
          ),
        ),
      );
    }
  });
}
