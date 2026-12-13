import 'store_product_name.dart';

/// One feeding or treatment, including historical records saved outside Store.
class PondRecordEntry {
  /// Both calendar and history entry points use this order, independently of
  /// the history service's newest-update-first ordering.
  static int compareDailyRows(
    Map<String, dynamic> a,
    Map<String, dynamic> b, {
    required bool feed,
  }) {
    final dateKey = feed ? 'feed_date' : 'treatment_date';
    final dateOrder = '${a[dateKey] ?? a['application_date'] ?? ''}'.compareTo(
      '${b[dateKey] ?? b['application_date'] ?? ''}',
    );
    if (dateOrder != 0) return dateOrder;
    if (feed) {
      final sessionOrder = ((a['session_number'] as num?) ?? 0).compareTo(
        (b['session_number'] as num?) ?? 0,
      );
      if (sessionOrder != 0) return sessionOrder;
    }
    final createdOrder = '${a['created_at'] ?? ''}'.compareTo(
      '${b['created_at'] ?? ''}',
    );
    return createdOrder != 0
        ? createdOrder
        : '${a['id']}'.compareTo('${b['id']}');
  }

  const PondRecordEntry({
    required this.id,
    required this.date,
    required this.name,
    required this.quantity,
    this.session,
    this.inventoryProductId,
    this.feedProductId,
    this.unit = '',
    this.revision,
    this.expectedRevision,
    this.sessionLabel,
  });
  final String id, name, unit;
  final DateTime date;
  final double? quantity;
  final int? session;
  final String? inventoryProductId, feedProductId, revision, expectedRevision;
  final String? sessionLabel;
  bool get fromStore => inventoryProductId != null;
  String get displayName => fromStore ? formatStoreProductName(name) : name;
  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String().substring(0, 10),
    'name': name.trim(),
    'quantity': quantity,
    'session': session,
    'inventory_product_id': inventoryProductId,
    'feed_product_id': feedProductId,
    'unit': unit,
    'revision': revision,
    'expected_revision': expectedRevision,
    'session_label': sessionLabel,
  };
  factory PondRecordEntry.fromJson(Map<String, dynamic> row) => PondRecordEntry(
    id: row['id'] as String,
    date: DateTime.parse(row['date'] as String),
    name: row['name'] as String? ?? '',
    quantity: (row['quantity'] as num?)?.toDouble(),
    session: (row['session'] as num?)?.toInt(),
    inventoryProductId: row['inventory_product_id'] as String?,
    feedProductId: row['feed_product_id'] as String?,
    unit: row['unit'] as String? ?? '',
    revision: row['revision'] as String?,
    sessionLabel: row['session_label'] as String?,
  );

  /// Original observations returned by the authorized cycle-history service.
  /// Keep IDs and revisions so editing never creates a replacement observation.
  factory PondRecordEntry.fromDailyRecord(
    Map<String, dynamic> row, {
    required bool feed,
  }) {
    final product = row['feed_products'] as Map?;
    final name =
        row['display_name_snapshot'] ??
        row['display_name'] ??
        [product?['brand'], product?['product_name']]
            .where(
              (value) => value != null && value.toString().trim().isNotEmpty,
            )
            .join(' · ');
    return PondRecordEntry(
      id: row['id'] as String,
      date: DateTime.parse(
        (feed
                ? row['feed_date']
                : row['treatment_date'] ??
                      row['application_date'].toString().substring(0, 10))
            as String,
      ),
      name: name.toString().isEmpty ? 'Saved feed product' : name.toString(),
      quantity: (row[feed ? 'quantity_kg' : 'quantity'] as num?)?.toDouble(),
      session: (row['session_number'] as num?)?.toInt(),
      sessionLabel: row['session_label'] as String?,
      inventoryProductId: row['inventory_product_id'] as String?,
      feedProductId: row['feed_product_id'] as String?,
      unit: feed ? 'kg' : row['unit'] as String? ?? '',
      revision: row['updated_at'] as String?,
    );
  }
  void validate(DateTime first, DateTime today, {required bool feed}) {
    final q = quantity;
    if (date.isBefore(first) || date.isAfter(today)) {
      throw const FormatException(
        'Choose a date within this pond cycle, up to today.',
      );
    }
    if (name.trim().isEmpty || name.trim().length > 120) {
      throw const FormatException(
        'Enter a product name, up to 120 characters.',
      );
    }
    if (q == null ||
        !q.isFinite ||
        q <= 0 ||
        q > 999999999 ||
        (q * 1000 - (q * 1000).round()).abs() > .000001) {
      throw const FormatException(
        'Enter a quantity above 0, with up to 3 decimal places.',
      );
    }
    if (feed && (session == null || session! < 1)) {
      throw const FormatException('Choose a valid feeding.');
    }
    if (inventoryProductId?.trim().isEmpty ?? true) {
      throw FormatException(
        feed
            ? 'Select a feed product from this farm’s Store.'
            : 'Select a treatment product from this farm’s Store.',
      );
    }
  }
}
