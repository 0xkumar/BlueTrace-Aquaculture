/// Stocking day is DOC 0. UTC calendar dates avoid daylight saving
/// transitions changing the answer for a report entered that day.
int daysOfCulture(DateTime reportDate, DateTime stockingDate) =>
    DateTime.utc(reportDate.year, reportDate.month, reportDate.day)
        .difference(
          DateTime.utc(stockingDate.year, stockingDate.month, stockingDate.day),
        )
        .inDays;

/// Quantities are stored in grams to keep the daily total and its breakdown
/// consistent when the database rounds kilograms to three decimal places.
List<double> dailyFeedQuantities(List<double?> sessions, double total) {
  if (sessions.length != 4 || !total.isFinite || total <= 0) {
    throw const FormatException('Enter a positive total day feed.');
  }
  int grams(double value) {
    if (!value.isFinite || value < 0 || value > 999999999) {
      throw const FormatException('Enter valid feed quantities.');
    }
    final result = (value * 1000).round();
    if ((value * 1000 - result).abs() > 0.00001) {
      throw const FormatException('Use at most three decimal places for feed.');
    }
    return result;
  }

  final totalGrams = grams(total);
  final values = sessions.map((value) => grams(value ?? 0)).toList();
  final sum = values.fold<int>(0, (sum, value) => sum + value);
  if (sum > totalGrams) {
    throw const FormatException('Total day feed cannot be less than Feed 1–4.');
  }
  return [...values, totalGrams - sum].map((value) => value / 1000).toList();
}

enum TrayReading {
  empty('EMPTY', 'Empty', '< 10%'),
  few('FEW', 'A few left', '10–35%'),
  lot('LOT', 'A lot left', '> 35%');

  const TrayReading(this.code, this.label, this.range);
  final String code, label, range;
}
