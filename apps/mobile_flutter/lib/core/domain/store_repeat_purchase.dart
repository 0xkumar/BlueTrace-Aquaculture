import 'dart:convert';

import 'store_feed_catalog.dart';
import 'store_purchase_package.dart';
import 'store_stock_history.dart';
import 'store_product_name.dart';
import 'store_product_visibility.dart';

class StoreRepeatPurchase {
  const StoreRepeatPurchase(this.key, this.receipt);

  final String key;
  final StoreStockAddition receipt;

  String get name => receipt.name;
  String get category => receipt.category;
  String get identityName => storeProductIdentityName(
    category: category,
    name: receipt.data['name'] as String? ?? name,
    brand: brand,
    feedCode: feedCode,
  );
  String get identityKey => storeProductNameKey(identityName);
  String get brand => canonicalStoreBrand(
    receipt.data['brand'] as String? ?? receipt.data['name'] as String? ?? '',
  );
  String get feedCode =>
      (receipt.data['feed_code'] ?? receipt.data['feed_number'])?.toString() ??
      '';
  double? get weight => receipt.packageWeight;
  String get unit => receipt.unit;
  String get packageUnit => receipt.packageUnit;

  String get packagePrice {
    final cost = receipt.totalPrice;
    final size = weight ?? 1;
    if (cost == null ||
        !cost.isFinite ||
        cost < 0 ||
        !size.isFinite ||
        size <= 0 ||
        receipt.quantity <= 0) {
      return '';
    }
    // History quantities are stock kg/L, including receipts originally
    // entered as packages. A new purchase needs the price of one package.
    return (cost * size / receipt.quantity).toStringAsFixed(2);
  }

  String get label {
    final size = weight;
    final package = storePackageTypes[packageUnit] ?? packageUnit;
    final amount = size == null
        ? ''
        : size.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
    return [
      name,
      if (amount.isNotEmpty) '$amount ${unit == 'L' ? 'Liters' : 'Kgs'}',
      if (package.isNotEmpty) package,
    ].join(' · ');
  }
}

// Historical receipts remain available for reports. Only eligible pack options
// supply product suggestions; deleted unused and long-empty packs do not.
List<StoreRepeatPurchase> storeFarmProducts(
  Iterable<StoreStockAddition> history,
  Iterable<Map<String, dynamic>> stock,
) {
  final rows = history.toList();
  final ids = rows.map((r) => r.data['product_id']).toSet();
  for (final item in stock) {
    if (ids.contains(item['id'])) continue;
    if (!storeProductSelectable(item) ||
        ((item['purchased_total'] as num? ?? 0) <= 0 &&
            item['ever_used'] != true)) {
      continue;
    }
    rows.add(
      StoreStockAddition({
        ...item,
        'id': 'product-${item['id']}',
        'product_id': item['id'],
        'quantity': (item['purchased_total'] as num? ?? 0) > 0
            ? item['purchased_total']
            : 1,
      }),
    );
  }
  final stockById = {for (final item in stock) item['id']: item};
  final activeRows = rows.where((row) {
    final item = stockById[row.data['product_id']];
    return item == null ||
        item['retired_at'] == null && storeProductSelectable(item);
  });
  return [
    for (final category in rows.map((r) => r.category).toSet())
      ...storeRepeatPurchases(activeRows, category),
  ];
}

List<StoreRepeatPurchase> storeRepeatPurchases(
  Iterable<StoreStockAddition> history,
  String category,
) {
  final rows =
      history
          .where((row) => row.category == category && row.quantity > 0)
          .toList()
        ..sort((a, b) {
          final day = (b.purchaseDate ?? DateTime(1)).compareTo(
            a.purchaseDate ?? DateTime(1),
          );
          if (day != 0) return day;
          final time = (b.addedAt ?? DateTime(1)).compareTo(
            a.addedAt ?? DateTime(1),
          );
          return time != 0 ? time : b.id.compareTo(a.id);
        });
  final choices = <String, StoreRepeatPurchase>{};
  for (final row in rows) {
    final product = StoreRepeatPurchase('', row);
    if (category == 'Feed' &&
        (product.brand.isEmpty || product.feedCode.isEmpty)) {
      continue;
    }
    final key =
        row.data['product_id'] as String? ??
        jsonEncode([
          product.identityKey,
          row.unit,
          row.packageWeight,
          row.packageUnit,
        ]);
    choices.putIfAbsent(key, () => StoreRepeatPurchase(key, row));
  }
  return choices.values.toList();
}
