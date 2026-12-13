import 'package:aqualedger_mobile/core/domain/pond_cycle_identity.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> cycle(
  String id,
  String date, {
  String pond = 'pond-a',
  int? number,
}) => {
  'id': id,
  'pond_id': pond,
  'stocking_date': date,
  'cycle_number': ?number,
};

void main() {
  test(
    'legacy cycles receive chronological numbers independently per pond',
    () {
      final rows = [
        cycle('third', '2026-06-01'),
        cycle('other', '2024-01-01', pond: 'pond-b'),
        cycle('first', '2024-01-01'),
        cycle('second', '2025-01-01'),
      ];
      ensureDemoPondCycleNumbers(rows);
      expect(rows.map((row) => row['cycle_number']), [3, 1, 1, 2]);
    },
  );

  test('numbers remain stable after sorting or correcting cycle dates', () {
    final rows = [cycle('first', '2024-01-01'), cycle('second', '2025-01-01')];
    ensureDemoPondCycleNumbers(rows);
    rows.first['stocking_date'] = '2026-01-01';
    rows.sort(
      (a, b) => '${a['stocking_date']}'.compareTo('${b['stocking_date']}'),
    );
    ensureDemoPondCycleNumbers(rows);
    expect(rows.singleWhere((row) => row['id'] == 'first')['cycle_number'], 1);
    expect(rows.singleWhere((row) => row['id'] == 'second')['cycle_number'], 2);
  });

  test(
    'a new crop follows the highest saved number instead of list position',
    () {
      final rows = [
        cycle('ten', '2026-01-01', number: 10),
        cycle('two', '2024-01-01', number: 2),
        cycle('other', '2026-01-01', pond: 'pond-b', number: 50),
      ];
      expect(nextDemoPondCycleNumber(rows, 'pond-a'), 11);
      expect(nextDemoPondCycleNumber(rows, 'pond-b'), 51);
      expect(nextDemoPondCycleNumber(rows, 'new-pond'), 1);
    },
  );

  test('missing numbers are assigned once without replacing saved numbers', () {
    final rows = [
      cycle('saved', '2025-01-01', number: 7),
      cycle('missing', '2024-01-01'),
    ];
    ensureDemoPondCycleNumbers(rows);
    expect(rows.last['cycle_number'], 8);
    ensureDemoPondCycleNumbers(rows);
    expect(rows.last['cycle_number'], 8);
  });

  test(
    'duplicate or invalid saved identities are reported instead of renumbered',
    () {
      for (final rows in [
        [
          cycle('a', '2024-01-01', number: 1),
          cycle('b', '2025-01-01', number: 1),
        ],
        [cycle('a', '2024-01-01', number: 0)],
        [
          <String, dynamic>{'id': 'missing-pond'},
        ],
      ]) {
        expect(() => ensureDemoPondCycleNumbers(rows), throwsFormatException);
      }
    },
  );
}
