import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/domain/store_feed_catalog.dart';
import '../../core/domain/store_stock_history.dart';
import '../../core/domain/store_product_name.dart';

final _money = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);
final _quantity = NumberFormat.decimalPattern('en_IN')
  ..maximumFractionDigits = 3;

String purchaseJournalMoney(num? value) =>
    value == null || !value.isFinite ? '—' : _money.format(value);

String purchaseJournalQuantity(num value) =>
    value.isFinite ? _quantity.format(value) : '—';

String purchaseJournalName(StoreStockAddition row) {
  final brand = (row.data['brand'] as String? ?? '').trim();
  final code = row.data['feed_code'] ?? row.data['feed_number'];
  if (row.category == 'Feed' && brand.isNotEmpty && code != null) {
    final displayBrand = canonicalStoreBrand(brand) == 'Avanti'
        ? storeBrandLabel('Avanti')
        : formatStoreProductName(brand);
    return '$displayBrand · No. $code';
  }
  // Older receipts can have only the complete saved product name.
  final name = row.name;
  return row.category == 'Feed'
      ? name.replaceFirst(RegExp(r'^Avanti\b', caseSensitive: false), 'Avanthi')
      : name;
}

IconData purchaseJournalCategoryIcon(String category) => switch (category) {
  'Feed' => Icons.shopping_bag_outlined,
  'Probiotics' => Icons.water_drop_outlined,
  'Minerals' => Icons.diamond_outlined,
  'Chemicals' => Icons.science_outlined,
  'Supplements' => Icons.spa_outlined,
  'PL Purchase' => Icons.set_meal_outlined,
  _ => Icons.inventory_2_outlined,
};

/// Package weight is measured in kg by the inventory purchase API. Do not
/// interpret it as a volume conversion for products stored in litres.
String? purchaseJournalPackages(StoreStockAddition row) {
  final weight = row.packageWeight;
  if (weight == null ||
      !weight.isFinite ||
      weight <= 0 ||
      row.unit.trim().toLowerCase() != 'kg' ||
      !row.quantity.isFinite ||
      row.quantity <= 0) {
    return null;
  }
  final count = row.quantity / weight;
  if (!count.isFinite || count <= 0) return null;
  final packageUnit = row.packageUnit.trim();
  if (packageUnit.isEmpty) return null;
  final unit = count == 1
      ? switch (packageUnit) {
          'bags' => 'bag',
          'packs' => 'pack',
          'packets' => 'packet',
          'bottles' => 'bottle',
          'boxes' => 'box',
          'units' => 'unit',
          _ => packageUnit,
        }
      : packageUnit;
  return '${purchaseJournalQuantity(count)} $unit × '
      '${purchaseJournalQuantity(weight)} kg';
}
