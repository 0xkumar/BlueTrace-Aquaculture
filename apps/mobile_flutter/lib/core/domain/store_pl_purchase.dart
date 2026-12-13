/// Calendar date used by Store purchase forms, independent of device timezone.
DateTime storePlToday({DateTime? now}) {
  final india = (now ?? DateTime.now()).toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  return DateTime(india.year, india.month, india.day);
}

const storePlMaximumQuantity = 1000000000;
final _maximumMoneyMinor = BigInt.parse('999999999999');
final _maximumEachMicros = BigInt.parse('9999999999999999');

BigInt _decimalUnits(String value, int decimals, {required String label}) {
  final input = value.trim();
  if (!RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$').hasMatch(input)) {
    throw FormatException('Enter a valid $label.');
  }
  final parts = input.split('.');
  final fraction = parts.length == 2 ? parts[1] : '';
  if (fraction.length > decimals) {
    throw FormatException('$label allows up to $decimals decimal places.');
  }
  return BigInt.parse(parts[0].isEmpty ? '0' : parts[0]) *
          BigInt.from(10).pow(decimals) +
      BigInt.parse(fraction.padRight(decimals, '0'));
}

String _formatUnits(BigInt value, int decimals, {bool fixed = false}) {
  final digits = value.toString().padLeft(decimals + 1, '0');
  final whole = digits.substring(0, digits.length - decimals);
  final fraction = digits.substring(digits.length - decimals);
  if (fixed) return '$whole.$fraction';
  final trimmed = fraction.replaceFirst(RegExp(r'0+$'), '');
  return trimmed.isEmpty ? whole : '$whole.$trimmed';
}

BigInt _eachPriceMicros(String rupees) {
  final value = _decimalUnits(rupees, 6, label: 'price per PL');
  if (value > _maximumEachMicros) {
    throw const FormatException('Price per PL is too large.');
  }
  return value;
}

/// Converts entered rupees (six decimals) or paise (four decimals) exactly.
/// Monetary values remain decimal strings until PostgreSQL parses them.
String plPriceInRupees(String entered, bool paise) {
  final micros = paise
      ? _decimalUnits(entered, 4, label: 'price in paise')
      : _eachPriceMicros(entered);
  if (micros > _maximumEachMicros) {
    throw const FormatException('Price per PL is too large.');
  }
  return _formatUnits(micros, 6);
}

/// Changes the displayed unit without changing the price's actual INR value.
String plPriceFromRupees(String rupees, {required bool paise}) {
  final micros = _eachPriceMicros(rupees);
  return _formatUnits(micros, paise ? 4 : 6);
}

String normalizePlMoney(String entered) {
  final minor = _decimalUnits(entered, 2, label: 'amount');
  if (minor > _maximumMoneyMinor) {
    throw const FormatException('Amount must not exceed 9999999999.99.');
  }
  return _formatUnits(minor, 2, fixed: true);
}

/// Store carrying values can contain several purchases and exceed one invoice.
BigInt plCostInMinorUnits(String value) =>
    _decimalUnits(value, 2, label: 'PL cost');

String plCostFromMinorUnits(BigInt value) {
  if (value.isNegative) {
    throw const FormatException('PL cost cannot be negative.');
  }
  return _formatUnits(value, 2, fixed: true);
}

/// Invoice cost and transport are shared by purchased and bonus PL alike.
String calculatedPlLandedCost(
  String totalPrice,
  String transportationCharges,
) => plCostFromMinorUnits(
  plCostInMinorUnits(normalizePlMoney(totalPrice)) +
      plCostInMinorUnits(normalizePlMoney(transportationCharges)),
);

/// A display price only. Allocations use the unrounded carrying value in paise.
String calculatedPlEffectivePrice(int totalPl, String totalCost) {
  if (totalPl <= 0) {
    throw const FormatException('Enter a PL quantity greater than zero.');
  }
  final quantity = BigInt.from(totalPl);
  final numerator = plCostInMinorUnits(totalCost) * BigInt.from(10000);
  final micros = (numerator * BigInt.two + quantity) ~/ (quantity * BigInt.two);
  return _formatUnits(micros, 6);
}

/// Weighted average cost, rounded once to paise; draining stock takes its rest.
String allocatedPlCost(int availablePl, int quantity, String availableCost) {
  if (availablePl < 0 || quantity < 0 || quantity > availablePl) {
    throw const FormatException('Enter an available PL quantity.');
  }
  final value = plCostInMinorUnits(availableCost);
  if (quantity == 0) return '0.00';
  if (quantity == availablePl) return plCostFromMinorUnits(value);
  final denominator = BigInt.from(availablePl);
  final numerator = value * BigInt.from(quantity);
  return plCostFromMinorUnits(
    (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two),
  );
}

/// Purchased PL are charged; bonus PL are free. Round half up to whole paise.
String calculatedPlTotal(int purchased, String rupeesPrice) {
  if (purchased < 0 || purchased > storePlMaximumQuantity) {
    throw const FormatException('Enter a valid purchased PL quantity.');
  }
  final micros = _eachPriceMicros(rupeesPrice) * BigInt.from(purchased);
  final minor = (micros + BigInt.from(5000)) ~/ BigInt.from(10000);
  if (minor > _maximumMoneyMinor) {
    throw const FormatException(
      'Total PL price must not exceed 9999999999.99.',
    );
  }
  return _formatUnits(minor, 2, fixed: true);
}

class StorePlBalance {
  const StorePlBalance({
    required this.purchasedPl,
    required this.bonusPl,
    this.remainingCost = '0.00',
    this.hasRemainingCost = true,
  });
  const StorePlBalance.empty()
    : purchasedPl = 0,
      bonusPl = 0,
      remainingCost = '0.00',
      hasRemainingCost = true;

  factory StorePlBalance.fromJson(Map<String, dynamic> json) {
    int count(String key) {
      final value = json[key];
      if (value is int && value >= 0) return value;
      if (value is String && RegExp(r'^\d+$').hasMatch(value)) {
        return int.parse(value);
      }
      throw const FormatException('Invalid PL balance received.');
    }

    final balance = StorePlBalance(
      purchasedPl: count('purchased_pl'),
      bonusPl: count('bonus_pl'),
      remainingCost: json['remaining_cost'] == null
          ? '0.00'
          : plCostFromMinorUnits(
              plCostInMinorUnits(json['remaining_cost'].toString()),
            ),
      hasRemainingCost: json['remaining_cost'] != null,
    );
    if (count('total_pl') != balance.totalPl) {
      throw const FormatException('Invalid PL balance received.');
    }
    return balance;
  }

  final int purchasedPl;
  final int bonusPl;
  final String remainingCost;

  /// Older servers and members without price access return quantities only.
  /// Keep their unavailable value separate from an explicitly recorded zero.
  final bool hasRemainingCost;
  int get totalPl => purchasedPl + bonusPl;
}

class StorePlRemoval {
  const StorePlRemoval({
    required this.farmId,
    required this.date,
    required this.quantity,
    required this.eachPrice,
    required this.totalPrice,
  });

  final String farmId;
  final DateTime date;
  final int quantity;
  final String eachPrice;
  final String totalPrice;

  void validate({DateTime? today}) {
    StorePlRecord(
      farmId: farmId,
      date: date,
      removing: true,
      purchasedPl: quantity,
      bonusPl: 0,
      eachPrice: eachPrice,
      totalPrice: totalPrice,
      transportationCharges: '0',
    ).validate(today: today);
    if (quantity <= 0 || quantity > storePlMaximumQuantity) {
      throw const FormatException('Enter a valid PL quantity to remove.');
    }
    if (normalizePlMoney(totalPrice) !=
        calculatedPlTotal(quantity, eachPrice)) {
      throw const FormatException(
        'Total PL price must equal quantity × price.',
      );
    }
  }

  Map<String, dynamic> rpcParams(String request) => {
    'p_request': request,
    'p_farm': farmId,
    'p_date':
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}',
    'p_quantity': quantity,
    'p_each_price': plPriceInRupees(eachPrice, false),
    'p_total_price': normalizePlMoney(totalPrice),
  };
}

class StorePlRecord {
  const StorePlRecord({
    required this.farmId,
    required this.date,
    required this.removing,
    required this.purchasedPl,
    required this.bonusPl,
    required this.eachPrice,
    required this.totalPrice,
    required this.transportationCharges,
  });

  final String farmId;
  final DateTime date;
  final bool removing;
  final int purchasedPl;
  final int bonusPl;
  final String eachPrice;
  final String totalPrice;
  final String transportationCharges;
  int get totalPl => purchasedPl + bonusPl;
  String get dateKey =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void validate({DateTime? today}) {
    final selected = DateTime(date.year, date.month, date.day);
    final current = today ?? storePlToday();
    final lastDate = DateTime(current.year, current.month, current.day);
    if (farmId.trim().isEmpty) {
      throw const FormatException('Choose a farm.');
    }
    if (selected.isBefore(DateTime(2000)) || selected.isAfter(lastDate)) {
      throw const FormatException('Choose a purchase date from 2000 to today.');
    }
    if (purchasedPl < 0 ||
        purchasedPl > storePlMaximumQuantity ||
        bonusPl < 0 ||
        bonusPl > storePlMaximumQuantity ||
        (removing ? totalPl == 0 : purchasedPl == 0)) {
      throw FormatException(
        removing
            ? 'Enter purchased PL or bonus PL to remove.'
            : 'Enter purchased PL greater than zero and a valid bonus PL quantity.',
      );
    }
    _eachPriceMicros(eachPrice);
    normalizePlMoney(totalPrice);
    normalizePlMoney(transportationCharges);
  }

  Map<String, dynamic> rpcParams(String request) => {
    'p_request': request,
    'p_farm': farmId,
    'p_date': dateKey,
    'p_removing': removing,
    'p_purchased': purchasedPl,
    'p_bonus': bonusPl,
    'p_each_price': plPriceInRupees(eachPrice, false),
    'p_total_price': normalizePlMoney(totalPrice),
    'p_transport': normalizePlMoney(transportationCharges),
  };
}
