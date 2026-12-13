import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:flutter_test/flutter_test.dart';

PondCycle cycle(String id, String stocked, int? saved, {String? harvested}) =>
    PondCycle.fromRow({
      'id': id,
      'stocking_date': stocked,
      'cycle_number': saved,
      'harvest_date': harvested,
    });

void main() {
  test(
    'each stocking year starts at one regardless of harvest or lifetime number',
    () {
      final rows = [
        cycle('august', '2026-08-01', 23),
        cycle('december', '2025-12-01', 21, harvested: '2026-02-01'),
        cycle('march', '2026-03-01', 22),
        cycle('early', '2025-01-01', 20),
      ];
      expect(yearlyPondCycleNumbers(rows), {
        'early': 1,
        'december': 2,
        'march': 1,
        'august': 2,
      });
      expect(
        yearlyPondCycleNumbers(rows.reversed),
        yearlyPondCycleNumbers(rows),
      );
      expect(rows.map((c) => c.number), [23, 21, 22, 20]);
    },
  );
  test(
    'same-day ordering is stable and every pond is numbered independently',
    () {
      final first = cycle('b', '2026-01-01', 10);
      final second = cycle('a', '2026-01-01', 11);
      expect(yearlyPondCycleNumbers([second, first]), {'b': 1, 'a': 2});
      expect(yearlyPondCycleNumbers([cycle('other-pond', '2026-02-01', 99)]), {
        'other-pond': 1,
      });
      expect(
        yearlyPondCycleNumbers([
          cycle('z', '2025-01-01', null),
          cycle('a', '2025-01-01', null),
        ]),
        {'a': 1, 'z': 2},
      );
      expect(yearlyPondCycleNumbers([]), isEmpty);
    },
  );
}
