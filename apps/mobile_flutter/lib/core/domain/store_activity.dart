import 'dart:convert';
import 'package:intl/intl.dart';

class StoreActivity {
  StoreActivity.fromJson(Map<String, dynamic> row)
    : key = row['event_key'] as String,
      type = row['activity_type'] as String,
      occurredAt = DateTime.parse(row['occurred_at'] as String).toUtc(),
      actor = (row['actor_name'] as String?)?.trim().isNotEmpty == true
          ? (row['actor_name'] as String).trim()
          : 'Name not recorded',
      date = row['activity_date'] as String,
      time = row['activity_time'] as String,
      product =
          row['product_name']?.toString() ??
          (row['after_value'] as Map?)?['name']?.toString() ??
          (row['before_value'] as Map?)?['name']?.toString() ??
          'Product not recorded',
      before = activityValue(row['before_value']),
      after = activityValue(row['after_value']);

  final String key, type, actor, date, time;
  final DateTime occurredAt;
  final String product;
  final Map<String, dynamic>? before, after;
  String get shortLabel => switch (type) {
    'purchase_added' => 'Add',
    'purchase_edited' || 'stock_removal_edited' => 'Edit',
    'purchase_deleted' => 'Delete',
    'stock_removed' => 'Remove',
    'stock_removal_reversed' => 'Reverse',
    'stock_blocked' => 'Block',
    'stock_unblocked' => 'Unblock',
    'pack_retired' => 'Retire',
    'pack_restored' || 'product_restored' => 'Restore',
    'product_archived' => 'Archive',
    'farm_reset' => 'Reset',
    _ => 'Update',
  };
  Map<String, dynamic>? get original => before ?? after;
  Map<String, String> get beforeFields => activityFields(before);
  Map<String, String> get afterFields => activityFields(after);
  List<String> get changes {
    if (before == null || after == null) return [];
    final b = {
      'Product': before!['name']?.toString() ?? 'Not recorded',
      'Category': before!['category']?.toString() ?? 'Not recorded',
      ...beforeFields,
    };
    final a = {
      'Product': after!['name']?.toString() ?? 'Not recorded',
      'Category': after!['category']?.toString() ?? 'Not recorded',
      ...afterFields,
    };
    return [
      for (final key in {...b.keys, ...a.keys})
        if (b[key] != a[key])
          '$key: ${b[key] ?? 'Not recorded'} to ${a[key] ?? 'Not recorded'}',
    ];
  }

  String get label => switch (type) {
    'purchase_added' => 'Add to Store',
    'purchase_edited' => 'Purchase edited',
    'purchase_deleted' => 'Purchase deleted',
    'stock_removed' => 'Stock removed',
    'stock_removal_edited' => 'Stock removal edited',
    'stock_removal_reversed' => 'Stock removal reversed',
    'stock_blocked' => 'Stock blocked',
    'stock_unblocked' => 'Stock unblocked',
    'pack_retired' => 'Pack retired',
    'pack_restored' => 'Pack restored',
    'product_archived' => 'Product archived',
    'product_restored' => 'Product restored',
    'farm_reset' => 'Farm reset',
    _ => 'Store updated',
  };
}

class StoreActivityPage {
  const StoreActivityPage(this.items, {required this.hasMore});
  final List<StoreActivity> items;
  final bool hasMore;
}

// Demo farms use India time, matching the demo's operational date rules. Live
// activity dates/times are calculated by PostgreSQL in the farm's timezone.
Map<String, dynamic> demoStoreActivity({
  required String key,
  required String farm,
  required String type,
  required String actor,
  DateTime? at,
  Map<String, dynamic>? before,
  Map<String, dynamic>? after,
}) {
  final utc = (at ?? DateTime.now()).toUtc();
  final local = utc.add(const Duration(hours: 5, minutes: 30));
  String two(int n) => n.toString().padLeft(2, '0');
  return {
    'event_key': key,
    'farm_id': farm,
    'activity_type': type,
    'occurred_at': utc.toIso8601String(),
    'actor_name': actor,
    'activity_date': '${local.year}-${two(local.month)}-${two(local.day)}',
    'activity_time': '${two(local.hour)}:${two(local.minute)}',
    'product_name': (after ?? before)?['name'],
    'before_value': activityValue(before),
    'after_value': activityValue(after),
  };
}

// JSON copies prevent later in-memory edits from changing an earlier event.
Map<String, dynamic>? activityValue(dynamic value) => value is Map
    ? Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map)
    : null;

String activityNumber(dynamic value) {
  final n = num.tryParse(value?.toString() ?? '');
  return n == null ? 'Not recorded' : NumberFormat('#,##0.###').format(n);
}

Map<String, String> activityFields(Map<String, dynamic>? value) {
  if (value == null) return {};
  String money(dynamic v) =>
      '₹${NumberFormat('#,##0.00').format(num.parse(v.toString()))}';
  return {
    if (value['quantity'] != null)
      'Quantity': '${activityNumber(value['quantity'])} ${value['unit'] ?? ''}'
          .trim(),
    if (value['purchased_pl'] != null)
      'Purchased PL': activityNumber(value['purchased_pl']),
    if (value['bonus_pl'] != null)
      'Bonus PL': activityNumber(value['bonus_pl']),
    if (value['package_unit'] != null)
      'Pack':
          '${value['package_unit']} / ${activityNumber(value['package_weight'])} ${value['unit'] ?? ''}',
    if (value['total_cost'] != null) 'Total': money(value['total_cost']),
    if (value['each_price'] != null)
      'Price / PL':
          '₹${NumberFormat('#,##0.######').format(num.parse(value['each_price'].toString()))}',
    if (value['transport_cost'] != null)
      'Transport': money(value['transport_cost']),
    if (value['record_date'] != null)
      'Date': DateFormat(
        'd MMM yyyy',
      ).format(DateTime.parse(value['record_date'].toString())),
    if (value['availability'] != null)
      'Availability': value['availability'].toString(),
    if (value['status'] != null) 'Status': value['status'].toString(),
  };
}

// Demo persistence and live SQL use the same compact, historical value shape.
Map<String, dynamic> demoActivitySnapshot(
  Map row, {
  Map? product,
  bool variant = false,
}) {
  if (row['payload'] is Map && product == null && !variant) {
    final p = row['payload'] as Map;
    final removing = p['p_removing'] == true;
    return activityValue({
      'name': 'PL',
      'category': 'Seed',
      'quantity': (p['p_purchased'] as num) + (p['p_bonus'] as num),
      'unit': 'PL',
      'each_price': p['p_each_price'],
      'purchased_pl': p['p_purchased'],
      'bonus_pl': p['p_bonus'],
      'total_cost': removing ? row['carrying_cost'] : p['p_total_price'],
      if (!removing) 'transport_cost': p['p_transport'],
      'record_date': p['p_date'],
      'added_by': row['actor_name_snapshot'],
      'added_at': row['created_at'],
      'added_display': demoActivityAddedDisplay(row['created_at']),
    })!;
  }
  final p = product ?? row;
  return activityValue({
    'name': p['name'],
    'category': p['category'],
    'unit': p['unit'],
    'package_weight': p['package_weight'],
    'package_unit': p['package_unit'],
    if (!variant) 'quantity': row['quantity'],
    if (!variant) 'total_cost': row['cost'] ?? row['total_cost'],
    if (!variant) 'record_date': row['record_date'],
    if (!variant) 'added_by': row['actor_name_snapshot'],
    if (!variant) 'added_at': row['received_at'] ?? row['created_at'],
    if (!variant)
      'added_display': demoActivityAddedDisplay(
        row['received_at'] ?? row['created_at'],
      ),
    if (variant)
      'status': p['retired_at'] != null
          ? 'Retired'
          : p['archived_at'] != null
          ? 'Archived'
          : 'Available',
  })!;
}

String? demoActivityAddedDisplay(dynamic value) {
  final at = DateTime.tryParse(value?.toString() ?? '');
  return at == null
      ? null
      : '${DateFormat('d MMM yyyy, h:mm a').format(at.toUtc().add(const Duration(hours: 5, minutes: 30)))} (farm time)';
}
