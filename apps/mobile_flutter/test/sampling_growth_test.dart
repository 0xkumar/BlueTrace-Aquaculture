import 'dart:convert';

import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/domain/sampling_growth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('ADG uses the days between farmer-selected samples', () {
    expect(
      averageDailyGain(
        previousAbwG: 8,
        previousDate: DateTime(2026, 10, 1),
        currentAbwG: 10.53,
        currentDate: DateTime(2026, 10, 8),
      ),
      closeTo(.3614, .0001),
    );
  });

  test('ADG does not divide by zero or use reversed sampling dates', () {
    for (final current in [DateTime(2026, 10, 1), DateTime(2026, 9, 30)]) {
      expect(
        averageDailyGain(
          previousAbwG: 8,
          previousDate: DateTime(2026, 10, 1),
          currentAbwG: 10,
          currentDate: current,
        ),
        isNull,
      );
    }
  });

  test(
    'demo sample history preserves actual counts, weights and notes',
    () async {
      SharedPreferences.setMockInitialValues({
        'aqualedger.demo.counts.v1': [
          jsonEncode({
            'pond_id': 'pond-1',
            'sample_date': '2026-10-08',
            'count_value': 100,
            'sample_weight': 50,
            'sample_quantity': 5,
            'notes': 'Farmer sample',
          }),
        ],
      });

      final history = await DemoAppRepository().pondHistory('pond-1');
      final sample = history.counts.single;
      expect(sample.date, DateTime(2026, 10, 8));
      expect(sample.count, 100);
      expect(sample.averageBodyWeightG, 10);
      expect(sample.sampleWeight, 50);
      expect(sample.sampleQuantity, 5);
      expect(sample.notes, 'Farmer sample');
    },
  );
}
