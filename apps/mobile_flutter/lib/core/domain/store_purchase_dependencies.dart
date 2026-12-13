class StorePurchaseDependency {
  const StorePurchaseDependency(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get kind => data['kind'] as String;
  String? get pondId => data['pond_id'] as String?;
  String get pondName => data['pond_name'] as String? ?? 'Stock removal';
  String? get cropId => data['crop_id'] as String?;
  DateTime? get date =>
      DateTime.tryParse(data['activity_date'] as String? ?? '');
  double get quantity => (data['purchase_quantity'] as num).toDouble();
  double get totalQuantity => (data['total_quantity'] as num).toDouble();
  bool get protected => data['protected'] == true;
  bool get closed => data['closed'] == true;
  String? get sourceKey => data['source_key'] as String?;
  int get revision => (data['revision'] as num? ?? 0).toInt();
}

class StorePurchaseDependencies {
  const StorePurchaseDependencies(this.data);
  final Map<String, dynamic> data;
  int get revision => (data['revision'] as num).toInt();
  bool get blocked => data['blocked'] == true;
  bool get protected => data['protected'] == true;
  bool get canDelete => data['can_delete'] == true;
  bool get canManage => data['can_manage'] == true;
  double get quantity => (data['quantity'] as num).toDouble();
  double get remaining => (data['remaining'] as num).toDouble();
  List<StorePurchaseDependency> get items => [
    for (final row in data['items'] as List)
      StorePurchaseDependency(Map<String, dynamic>.from(row as Map)),
  ];
}
