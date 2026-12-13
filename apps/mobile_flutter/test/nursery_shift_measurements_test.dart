import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/domain/nursery_shift_measurements.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (kg, size, unit, expected) in [
    (0.145, 100.0, 'count', 15),
    (1.001, 0.4, 'g', 2503),
    (0.144, 100.0, 'count', 14),
    (0.146, 100.0, 'count', 15),
    (250.0, 2.5, 'g', 100000),
    (250.0, 400.0, 'count', 100000),
    (100.0, 3.0, 'g', 33333),
    (0.001, 1.2345, 'g', 1),
    (100000000.0, 10.0, 'count', 1000000000),
    (99999999.999, 9.9999, 'count', 999990000),
  ]) {
    test('$kg kg and $size $unit match SQL numeric rounding', () {
      expect(
        NurseryShiftMeasurements.calculateShrimp(
          weightKg: kg,
          shrimpSize: size,
          sizeUnit: unit,
        ),
        expected,
      );
      final request = NurseryShiftRequest(
        requestId: 'measured-request',
        sourcePondId: 'source',
        destinationPondId: 'destination',
        shiftDate: DateTime.now(),
        shiftedPl: expected,
        shiftedWeightKg: kg,
        shrimpSizeValue: size,
        shrimpSizeUnit: unit,
      );
      expect(request.validate, returnsNormally);
    });
  }

  test('rejects precision SQL would reject instead of tolerating noise', () {
    for (final (kg, size) in [
      (1.001000000000001, 0.4),
      (1.001, 0.4000000000000001),
      (250.0001, 2.5),
      (250.0, 2.50001),
    ]) {
      expect(
        NurseryShiftMeasurements.calculateShrimp(
          weightKg: kg,
          shrimpSize: size,
          sizeUnit: 'g',
        ),
        isNull,
      );
    }
  });

  test('invalid or out-of-range drafts cannot produce a shrimp total', () {
    for (final (kg, size, unit) in [
      (null, 1.0, 'g'),
      (1.0, null, 'g'),
      (1.0, 1.0, null),
      (1.0, 1.0, 'kg'),
      (0.0, 1.0, 'g'),
      (-1.0, 1.0, 'g'),
      (double.nan, 1.0, 'g'),
      (1.0, double.infinity, 'g'),
      (1.0, 0.0, 'g'),
      (100000000.001, 1.0, 'g'),
      (1.0, 100000000.0001, 'count'),
      (0.001, 100.0, 'g'),
      (100000000.0, 100.0, 'count'),
    ]) {
      expect(
        NurseryShiftMeasurements.calculateShrimp(
          weightKg: kg,
          shrimpSize: size,
          sizeUnit: unit,
        ),
        isNull,
      );
    }
  });
}
