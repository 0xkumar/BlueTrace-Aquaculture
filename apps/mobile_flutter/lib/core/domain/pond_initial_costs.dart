/// Parses an optional amount in rupees to the two decimal places stored by PostgreSQL.
double? parsePondRupees(String input) {
  final value = input.trim();
  if (value.isEmpty) return null;
  if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(value)) {
    throw const FormatException(
      'Enter a valid rupee amount (up to 2 decimal places).',
    );
  }
  final amount = double.tryParse(value);
  if (amount == null || !amount.isFinite || amount > 999999999999.99) {
    throw const FormatException(
      'Enter a valid rupee amount (up to 2 decimal places).',
    );
  }
  return amount;
}
