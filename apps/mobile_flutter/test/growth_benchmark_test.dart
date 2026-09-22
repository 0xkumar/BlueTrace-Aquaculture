import 'package:aqualedger_mobile/core/domain/growth_benchmark.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('growth status uses raw ABW against Expected ABW bands', () {
    expect(
      assessGrowth(pondAbwG: 7.99, expectedAbwG: 10).status,
      GrowthStatus.poor,
    );
    expect(
      assessGrowth(pondAbwG: 8, expectedAbwG: 10).status,
      GrowthStatus.average,
    );
    expect(
      assessGrowth(pondAbwG: 9.5, expectedAbwG: 10).status,
      GrowthStatus.good,
    );
    expect(
      assessGrowth(pondAbwG: 11.501, expectedAbwG: 10).status,
      GrowthStatus.excellent,
    );
  });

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

  test(
    'demo benchmark preserves supplied anchors while filling between them',
    () {
      final benchmark = GrowthBenchmark.fromAnchors(
        id: 'test',
        version: 'v1',
        species: Species.vannamei,
        anchors: const {1: .05, 20: .75, 54: 9.7, 55: 10, 150: 34.5},
      );
      expect(benchmark.expectedAbw(20), .75);
      expect(benchmark.expectedAbw(54), 9.7);
      expect(benchmark.expectedAbw(55), 10);
      expect(benchmark.expectedAbw(150), 34.5);
      expect(benchmark.expectedDailyGain(55), closeTo(.3, .0001));
    },
  );
}
