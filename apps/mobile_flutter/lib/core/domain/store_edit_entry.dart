import 'store_product_name.dart';
import 'store_product_visibility.dart';

/// One saved Store addition or removal, including its edit version.
class StoreEditEntry {
  StoreEditEntry(this.data);
  final Map<String, dynamic> data;

  String get id => data['id'] as String;
  String get kind => data['kind'] as String;
  bool get isPl => kind.startsWith('pl_');
  bool get isRemoval => kind == 'removal' || kind == 'pl_removal';
  bool get removing => isRemoval;
  String? get productId => data['product_id'] as String?;
  String get category => data['category'] as String? ?? (isPl ? 'PL' : 'Other');
  String get name => formatStoreProductName(data['name'] as String? ?? 'PL');
  String get unit => data['unit'] as String? ?? (isPl ? 'PL' : 'kg');
  double get quantity => (data['quantity'] as num).toDouble();
  double get purchaseQuantity =>
      (data['purchase_quantity'] as num?)?.toDouble() ?? quantity;
  String get purchaseUnit => data['purchase_unit'] as String? ?? unit;
  double? get packageWeight => (data['package_weight'] as num?)?.toDouble();
  String get packageUnit => data['package_unit'] as String? ?? 'units';
  DateTime? get createdAt =>
      DateTime.tryParse(data['created_at'] as String? ?? '');
  DateTime? get recordDate {
    final chosen = DateTime.tryParse(data['record_date'] as String? ?? '');
    final day =
        chosen ?? createdAt?.toUtc().add(const Duration(hours: 5, minutes: 30));
    return day == null ? null : DateTime(day.year, day.month, day.day);
  }

  double? get totalCost => (data['total_cost'] as num?)?.toDouble();
  int get revision => (data['revision'] as num?)?.toInt() ?? 0;
  double? get remaining => (data['remaining'] as num?)?.toDouble();
  double get consumedQuantity =>
      (data['consumed_quantity'] as num?)?.toDouble() ?? 0;
  bool get unitPriceLocked => data['unit_price_locked'] == true;
  bool get canEdit => data['can_edit'] == true;
  bool get canDelete => !removing && data['can_delete'] == true;
  bool get canManage => data['can_manage'] == true;
  bool get usageBlocked => data['usage_blocked'] == true;
  bool get protected => data['protected'] == true;
  bool get canEditProduct => data['can_edit_product'] == true;
  bool get canEditCategory =>
      !isPl &&
      !isRemoval &&
      editableStoreCategories.contains(category) &&
      (data['can_edit_category'] == true || canEditProduct);
  bool get canEditPrice => data['can_edit_price'] == true;
  String? get brand => data['brand'] as String?;
  String? get feedCode =>
      (data['feed_code'] ?? data['feed_number'])?.toString();
  double? get previousQuantity =>
      (data['previous_quantity'] as num?)?.toDouble();
  double? get quantityAfter => (data['quantity_after'] as num?)?.toDouble();
  String get actorName => data['actor_name'] as String? ?? 'Name not recorded';
  int get purchasedPl => (data['purchased_pl'] as num?)?.toInt() ?? 0;
  int get bonusPl => (data['bonus_pl'] as num?)?.toInt() ?? 0;
  String? get eachPrice => data['each_price']?.toString();
  String? get totalPrice => data['total_price']?.toString();
  String? get transportationCharges =>
      data['transportation_charges']?.toString();
}
