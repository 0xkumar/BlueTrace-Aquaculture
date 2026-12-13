class StoreMonthlyEntry {
  StoreMonthlyEntry(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'] as String;
  String get pondId => data['pond_id'] as String;
  String get pondName => data['pond_name'] as String? ?? 'Pond';
  DateTime get date => DateTime.parse(data['date'] as String);
  String get category => data['category'] as String? ?? 'Other expenses';
  String get description => data['description'] as String? ?? category;
  double? get amount => (data['amount'] as num?)?.toDouble();
  num? get quantity => data['quantity'] as num?;
  String? get unit => data['unit'] as String?;
  bool get hasUnpriced => data['has_unpriced'] == true || amount == null;
}

class StoreMonthlyPond {
  StoreMonthlyPond(this.data);
  final Map<String, dynamic> data;
  String get id => data['pond_id'] as String;
  String get name => data['pond_name'] as String;
  double get total => (data['total_cost'] as num? ?? 0).toDouble();
  int get entryCount => (data['entry_count'] as num? ?? 0).toInt();
  bool get hasUnpriced => data['has_unpriced'] == true;
}

class StoreMonthlyConsumption {
  StoreMonthlyConsumption(this.data);
  final Map<String, dynamic> data;
  String get month => data['month'] as String;
  DateTime get monthDate => DateTime.parse(month);
  List<String> get months =>
      ((data['months'] as List?) ?? [month]).cast<String>();
  bool get canViewFinancials => data['can_view_financials'] == true;
  bool get partialAccess => data['partial_access'] == true;
  List<StoreMonthlyPond> get ponds => [
    for (final row in data['ponds'] as List? ?? [])
      StoreMonthlyPond(Map<String, dynamic>.from(row as Map)),
  ];
  List<StoreMonthlyEntry> get entries => [
    for (final row in data['entries'] as List? ?? [])
      StoreMonthlyEntry(Map<String, dynamic>.from(row as Map)),
  ];
  double get total => ponds.fold(0, (sum, pond) => sum + pond.total);
  bool get hasUnpriced => ponds.any((pond) => pond.hasUnpriced);
}
