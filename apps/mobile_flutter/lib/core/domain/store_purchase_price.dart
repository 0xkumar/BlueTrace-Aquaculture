final _maximumQuantityThousandths = BigInt.parse('999999999000');
final _maximumBaseQuantityThousandths = BigInt.parse('99999999999999');
final _maximumMoneyPaise = BigInt.parse('99999999999999');

BigInt _decimalUnits(String raw, int decimals, String label) {
  final text = raw.trim();
  if (!RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(text)) {
    throw FormatException('Enter a valid $label.');
  }
  final parts = text.split('.');
  final fraction = (parts.length == 2 ? parts[1] : '').replaceFirst(
    RegExp(r'0+$'),
    '',
  );
  if (fraction.length > decimals) {
    throw FormatException('$label allows up to $decimals decimal places.');
  }
  return BigInt.parse(parts[0].isEmpty ? '0' : parts[0]) *
          BigInt.from(10).pow(decimals) +
      BigInt.parse(fraction.padRight(decimals, '0'));
}

BigInt _quantityThousandths(String quantity, {bool baseStock = false}) {
  final amount = _decimalUnits(quantity, 3, 'Quantity');
  final maximum = baseStock
      ? _maximumBaseQuantityThousandths
      : _maximumQuantityThousandths;
  if (amount <= BigInt.zero || amount > maximum) {
    throw FormatException(
      'Quantity must be greater than zero and no more than '
      '${baseStock ? '99999999999.999' : '999999999'}.',
    );
  }
  return amount;
}

String _roundedTotal(BigInt numerator, BigInt denominator) {
  final paise =
      (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two);
  if (paise > _maximumMoneyPaise) {
    throw const FormatException(
      'Total purchase price must not exceed 999999999999.99.',
    );
  }
  final digits = paise.toString().padLeft(3, '0');
  return '${digits.substring(0, digits.length - 2)}.'
      '${digits.substring(digits.length - 2)}';
}

/// Calculates a purchase total in rupees, rounded half up once to whole paise.
///
/// [quantity] and [divisor] accept up to three decimal places. [unitPrice]
/// accepts up to two. A Feed quantity entered in kg uses its bag weight as
/// [divisor]; purchases priced per entered unit use the default divisor of 1.
/// Saved purchase rates that repeat must retain their original frozen rate
/// when the user has not explicitly changed the price.
String calculatedStorePurchaseTotal({
  required String quantity,
  required String unitPrice,
  String divisor = '1',
}) {
  final amount = _quantityThousandths(quantity);
  final price = _decimalUnits(unitPrice, 2, 'Unit price');
  if (price > _maximumMoneyPaise) {
    throw const FormatException('Unit price must not exceed 999999999999.99.');
  }
  final divisorUnits = _decimalUnits(divisor, 3, 'Package weight');
  if (divisorUnits <= BigInt.zero) {
    throw const FormatException('Package weight must be greater than zero.');
  }

  // Quantity and divisor use the same scale, so their thousandths cancel.
  // Keep the ratio as integers until the final half-up rounding operation.
  return _roundedTotal(amount * price, divisorUnits);
}

/// Calculates an edited total using the saved price per base stock unit.
///
/// [quantity] is expressed in the base stock unit, with up to three decimal
/// places. [unitCost] retains the server's saved rate, with up to twenty decimal
/// places. The rate itself can exceed one invoice's limit when a purchase has
/// a small fractional quantity; the rounded total must remain within that limit.
String calculatedStorePurchaseTotalAtSavedRate({
  required String quantity,
  required String unitCost,
}) {
  final amount = _quantityThousandths(quantity, baseStock: true);
  final rate = _decimalUnits(unitCost, 20, 'Saved unit cost');
  // Thousandths of a unit × 10^-20 rupees per unit, converted to paise.
  return _roundedTotal(amount * rate, BigInt.from(10).pow(21));
}

/// Converts entered packages to the saved base stock quantity, with three
/// decimal places and the same half-up rounding as PostgreSQL numeric values.
String convertedStorePurchaseBaseQuantity({
  required String quantity,
  String packageWeight = '1',
}) {
  final amount = _quantityThousandths(quantity);
  final weight = _decimalUnits(packageWeight, 3, 'Package weight');
  if (weight <= BigInt.zero || weight > _maximumQuantityThousandths) {
    throw const FormatException(
      'Package weight must be greater than zero and no more than 999999999.',
    );
  }
  final numerator = amount * weight;
  final scale = BigInt.from(1000);
  final thousandths = (numerator * BigInt.two + scale) ~/ (scale * BigInt.two);
  if (thousandths <= BigInt.zero ||
      thousandths > _maximumBaseQuantityThousandths) {
    throw const FormatException(
      'Converted stock quantity must be at least 0.001 and no more than '
      '99999999999.999.',
    );
  }
  final digits = thousandths.toString().padLeft(4, '0');
  return '${digits.substring(0, digits.length - 3)}.'
      '${digits.substring(digits.length - 3)}';
}
