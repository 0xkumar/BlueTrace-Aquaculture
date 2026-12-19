import 'dart:convert';

import 'package:intl/intl.dart';

enum PondActivitySort { ponds, time }

class PondActivity {
  PondActivity.fromJson(Map<String, dynamic> row)
    : key = row['event_key'] as String,
      type = row['activity_type'] as String,
      category = row['category'] as String,
      pond = row['pond_name'] as String,
      actor = row['actor_name'] as String,
      occurredAt = DateTime.parse(row['occurred_at'] as String).toUtc(),
      date = row['activity_date'] as String,
      time = row['activity_time'] as String,
      before = _snapshot(row['before_value']),
      after = _snapshot(row['after_value']) {
    if (!const {'Add', 'Edit', 'Delete'}.contains(type) ||
        key.isEmpty ||
        category.isEmpty ||
        pond.isEmpty ||
        (type != 'Add' && before == null) ||
        (type != 'Delete' && after == null)) {
      throw const FormatException(
        'This activity does not have complete details.',
      );
    }
  }

  final String key, type, category, pond, actor, date, time;
  final DateTime occurredAt;
  final Map<String, dynamic>? before, after;
  Map<String, dynamic> get value => (type == 'Delete' ? before : after)!;
  String get quantity => pondActivityQuantity(value);
  String get productLabel {
    if (category != 'Feed') return category;
    final label = value['session_label']?.toString().trim();
    if (label != null && label.isNotEmpty) return label;
    final number = value['session_number'];
    if (number is num && number > 0) return 'Feed ${number.toInt()}';
    return category;
  }

  String get title =>
      '${switch (type) {
        'Add' => 'Added',
        'Edit' => 'Edited',
        _ => 'Deleted',
      }} ${category.toLowerCase()}';
  String get actedBy =>
      '${switch (type) {
        'Add' => 'Added',
        'Edit' => 'Edited',
        _ => 'Deleted',
      }} by $actor';
}

class PondActivityPage {
  const PondActivityPage(this.items, {required this.hasMore});
  final List<PondActivity> items;
  final bool hasMore;
}

// Sort a copy: the original time-ordered list remains the paging cursor source.
List<PondActivity> sortedPondActivities(
  Iterable<PondActivity> activities,
  PondActivitySort sort,
) => activities.toList()
  ..sort((a, b) {
    final day = b.date.compareTo(a.date);
    if (day != 0) return day;
    if (sort == PondActivitySort.ponds) {
      final pond = a.pond.toLowerCase().compareTo(b.pond.toLowerCase());
      if (pond != 0) return pond;
    }
    final time = b.occurredAt.compareTo(a.occurredAt);
    return time != 0 ? time : b.key.compareTo(a.key);
  });

Map<String, dynamic>? _snapshot(dynamic value) => value is Map
    ? Map.unmodifiable(
        Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map),
      )
    : null;

String pondActivityNumber(num value) => (NumberFormat.decimalPattern(
  'en_IN',
)..maximumFractionDigits = 3).format(value);

String pondActivityQuantity(Map<String, dynamic> value) {
  final quantity = value['quantity'];
  if (quantity is! num) return '—';
  return '${pondActivityNumber(quantity)}${value['unit'] == null ? '' : ' ${value['unit']}'}';
}

String pondActivityFieldLabel(String key) =>
    const {
      'product': 'Product',
      'record_date': 'Record date',
      'count_value': 'Count / kg',
      'sample_weight': 'Sample weight',
      'sample_quantity': 'Sample quantity',
      'session_number': 'Feed number',
      'session_label': 'Feed session',
      'previous_feed_kg': 'Previous feed (kg)',
      'previous_feed_through': 'Previous feed through',
      'purchased_pl': 'Purchased PL',
      'bonus_pl': 'Bonus PL',
      'ph': 'pH',
      'ph_morning': 'Morning pH',
      'ph_evening': 'Evening pH',
      'price_per_kg': 'Price / kg',
      'total_price': 'Total price',
      'source_pond': 'Source pond',
      'destination_pond': 'Destination pond',
      'shifted_weight_kg': 'Shifted weight (kg)',
      'closed_at': 'Closed at',
      'boundary_geojson': 'Boundary',
      'map_boundary_geojson': 'Map boundary',
      'pin_latitude': 'Pin latitude',
      'pin_longitude': 'Pin longitude',
    }[key] ??
    key
        .split('_')
        .map(
          (word) => word.isEmpty
              ? word
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');

String pondActivityFieldValue(String key, dynamic value) {
  if (value == null || value == '') return '—';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is num) return pondActivityNumber(value);
  if (value is List) {
    return value.map((v) => pondActivityFieldValue('', v)).join(', ');
  }
  if (key.endsWith('geojson')) return 'Boundary recorded';
  if (key == 'record_date' ||
      key.endsWith('_date') ||
      key == 'previous_feed_through') {
    final date = DateTime.tryParse(value.toString());
    if (date != null) return DateFormat('d MMM yyyy').format(date);
  }
  return value.toString().replaceAll('_', ' ');
}

Map<String, String> pondActivityFields(Map<String, dynamic> value) => {
  if (value['product'] != null) 'product': value['product'].toString(),
  if (value['quantity'] != null) 'quantity': pondActivityQuantity(value),
  for (final entry in value.entries)
    if (!const {
      'product',
      'quantity',
      'unit',
      'category',
      'pond_name',
    }.contains(entry.key))
      entry.key: pondActivityFieldValue(entry.key, entry.value),
};
