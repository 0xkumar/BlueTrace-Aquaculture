/// Farmer-entered pond measurements. Area is truncated in the selected unit
/// before conversion so 0.345556 acres is saved as 0.34 acres.
abstract final class PondMeasurements {
  static const squareMetersPerAcre = 4046.8564224;
  static const metersPerFoot = 0.3048;

  static double parseArea(String text) {
    final input = text.trim();
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(input)) {
      throw const FormatException('Enter a valid pond size.');
    }
    final parts = input.split('.');
    final decimals = parts.length == 1 ? '' : parts[1];
    final value = double.tryParse(
      '${parts[0]}.${decimals.padRight(2, '0').substring(0, 2)}',
    );
    if (value == null || !value.isFinite || value <= 0) {
      throw const FormatException('Pond size must be at least 0.01.');
    }
    return value;
  }

  static double squareMeters(double area, String unit) => switch (unit) {
    'acre' => area * squareMetersPerAcre,
    'hectare' => area * 10000,
    _ => throw const FormatException('Choose acres or hectares.'),
  };

  static double depthMeters(double depth, String unit) => switch (unit) {
    'feet' => depth * metersPerFoot,
    'meters' => depth,
    _ => throw const FormatException('Choose feet or meters.'),
  };
}
