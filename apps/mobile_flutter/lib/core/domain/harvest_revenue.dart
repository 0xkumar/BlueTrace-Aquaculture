/// Matches PostgreSQL round(weight_kg * price_per_kg, 2), using the stored
/// three-decimal kg and two-decimal rupee units rather than binary rounding.
double? harvestRevenueRupees(double? weightKg, double? pricePerKg) {
  if (weightKg == null ||
      pricePerKg == null ||
      !weightKg.isFinite ||
      !pricePerKg.isFinite ||
      weightKg < 0 ||
      pricePerKg < 0 ||
      weightKg > 999999999.999 ||
      pricePerKg > 9999999999.99) {
    return null;
  }
  final grams = BigInt.from((weightKg * 1000).round());
  final paise = BigInt.from((pricePerKg * 100).round());
  final totalPaise = (grams * paise + BigInt.from(500)) ~/ BigInt.from(1000);
  if (totalPaise > BigInt.parse('9999999999999999')) {
    return null;
  }
  return totalPaise.toDouble() / 100;
}
