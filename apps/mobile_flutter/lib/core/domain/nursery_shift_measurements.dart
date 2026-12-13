/// Uses the same decimal precision and positive nearest-integer rounding as
/// PostgreSQL numeric measurements. Binary-double arithmetic can turn an exact
/// half shrimp into a value just below the half and disagree with the server.
abstract final class NurseryShiftMeasurements {
  static const maxMeasurement = 100000000.0;
  static const maxShrimp = 1000000000;

  /// Returns null for an incomplete/out-of-range/over-precision measurement.
  /// [sizeUnit] is grams per shrimp (`g`) or shrimp per kilogram (`count`).
  static int? calculateShrimp({
    required double? weightKg,
    required double? shrimpSize,
    required String? sizeUnit,
  }) {
    if (weightKg == null ||
        shrimpSize == null ||
        !weightKg.isFinite ||
        !shrimpSize.isFinite ||
        weightKg <= 0 ||
        shrimpSize <= 0 ||
        weightKg > maxMeasurement ||
        shrimpSize > maxMeasurement ||
        (sizeUnit != 'g' && sizeUnit != 'count')) {
      return null;
    }
    final grams = _scaledDecimal(weightKg, 3);
    final size = _scaledDecimal(shrimpSize, 4);
    if (grams == null || size == null) return null;
    final numerator = sizeUnit == 'g'
        ? grams * BigInt.from(10000)
        : grams * size;
    final denominator = sizeUnit == 'g' ? size : BigInt.from(10000000);
    var total = numerator ~/ denominator;
    if ((numerator % denominator) * BigInt.two >= denominator) {
      total += BigInt.one;
    }
    if (total < BigInt.one || total > BigInt.from(maxShrimp)) return null;
    return total.toInt();
  }

  /// A valid entered decimal survives double.toString() without trailing binary
  /// noise. Scaling its decimal digits preserves half values exactly; BigInt
  /// also keeps the intermediate product exact on Flutter web.
  static BigInt? _scaledDecimal(double value, int decimalPlaces) {
    final parts = RegExp(
      r'^(\d+)(?:\.(\d+))?(?:e([+-]?\d+))?$',
    ).firstMatch(value.toString().toLowerCase());
    if (parts == null) return null;
    final fraction = parts.group(2) ?? '';
    final digits = BigInt.parse('${parts.group(1)}$fraction');
    final shift =
        decimalPlaces + int.parse(parts.group(3) ?? '0') - fraction.length;
    if (shift >= 0) return digits * BigInt.from(10).pow(shift);
    final divisor = BigInt.from(10).pow(-shift);
    return digits % divisor == BigInt.zero ? digits ~/ divisor : null;
  }
}
