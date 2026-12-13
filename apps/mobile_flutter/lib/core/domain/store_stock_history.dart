import 'store_product_name.dart';

class StoreStockAddition {
  StoreStockAddition(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get name =>
      category == 'Feed' &&
          data['brand'] != null &&
          (data['feed_code'] ?? data['feed_number']) != null
      ? '${formatStoreProductName(data['brand'] as String)} · No. ${data['feed_code'] ?? data['feed_number']}'
      : formatStoreProductName(data['name'] as String);
  String get category => data['category'] as String;
  String get unit => data['unit'] as String;
  double get quantity => (data['quantity'] as num).toDouble();
  // Older history responses lack the original input. Use the saved stock unit
  // rather than guessing whether a purchase was entered as kg or packages.
  double get purchaseQuantity {
    final amount = (data['purchase_quantity'] as num?)?.toDouble();
    return amount != null &&
            amount.isFinite &&
            amount > 0 &&
            (data['purchase_unit'] as String? ?? '').trim().isNotEmpty
        ? amount
        : quantity;
  }

  String get purchaseUnit {
    final amount = (data['purchase_quantity'] as num?)?.toDouble();
    final inputUnit = (data['purchase_unit'] as String? ?? '').trim();
    return amount != null &&
            amount.isFinite &&
            amount > 0 &&
            inputUnit.isNotEmpty
        ? inputUnit
        : unit;
  }

  // Available stock at this receipt, adjusted for saved Store corrections.
  // These are not lifetime purchases or today's remaining stock. Legacy rows
  // without snapshots stay unknown rather than reconstructing missing history.
  double? get previousQuantity =>
      (data['previous_quantity'] as num?)?.toDouble();
  double? get quantityAfter => (data['quantity_after'] as num?)?.toDouble();
  DateTime? get recordDate =>
      DateTime.tryParse(data['record_date'] as String? ?? '');
  DateTime? get addedAt =>
      DateTime.tryParse(data['received_at'] as String? ?? '');
  // The RPC supplies the farm-local day for older receipts without a chosen
  // date. Demo/older servers use the app's India farm-day convention.
  DateTime? get purchaseDate {
    final value =
        recordDate ??
        DateTime.tryParse(data['purchase_date'] as String? ?? '') ??
        addedAt?.toUtc().add(const Duration(hours: 5, minutes: 30));
    return value == null ? null : DateTime(value.year, value.month, value.day);
  }

  double? get totalPrice =>
      ((data['total_cost'] ?? data['cost']) as num?)?.toDouble();
  String get actorName => data['actor_name'] as String? ?? 'Name not recorded';
  String get actorRole => switch (data['actor_role']) {
    'OWNER' => 'Farm owner',
    'MANAGER' => 'Manager',
    'WORKER' => 'Worker',
    _ => 'Role not recorded',
  };
  double? get packageWeight => (data['package_weight'] as num?)?.toDouble();
  String get packageUnit => data['package_unit'] as String? ?? 'units';
  bool matches(String query, String selectedCategory) =>
      (selectedCategory == 'All' || category == selectedCategory) &&
      '$name ${data['name']} $category $actorName $actorRole'
          .toLowerCase()
          .contains(query.trim().toLowerCase());
}

class StoreAccess {
  const StoreAccess({required this.canAdd, required this.canRemove});
  final bool canAdd, canRemove;
}
