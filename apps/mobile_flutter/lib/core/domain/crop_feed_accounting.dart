/// Opening feed is a cumulative balance through [openingThrough]. Daily feed
/// after that date and dated nursery movements form the crop's net balance.
double cropFeedTotal({
  required DateTime through,
  double? openingKg,
  DateTime? openingThrough,
  required Iterable<({DateTime date, double kg})> daily,
  required Iterable<({DateTime date, double kg})> movements,
}) {
  DateTime day(DateTime value) =>
      DateTime.utc(value.year, value.month, value.day);
  final end = day(through);
  final cutoff = openingThrough == null ? null : day(openingThrough);
  final includeOpening =
      openingKg != null && (cutoff == null || !end.isBefore(cutoff));
  var total = includeOpening ? openingKg : 0.0;
  for (final entry in daily) {
    final date = day(entry.date);
    if (!date.isAfter(end) &&
        (!includeOpening || cutoff == null || date.isAfter(cutoff))) {
      total += entry.kg;
    }
  }
  for (final entry in movements) {
    if (!day(entry.date).isAfter(end)) total += entry.kg;
  }
  return total;
}

/// Explicit crop ownership wins over date boundaries. Date-only legacy rows
/// remain readable until their next save assigns a crop identity.
bool recordBelongsToCrop(
  Map<String, dynamic> row,
  Map<String, dynamic> pond,
  String dateKey,
) {
  if (row['pond_id'] != pond['id']) return false;
  if (row['crop_id'] != null) return row['crop_id'] == demoCropId(pond);
  final date = row[dateKey] as String?;
  final start = pond['stocking_date'] as String?;
  return date != null && start != null && date.compareTo(start) >= 0;
}

String demoCropId(Map<String, dynamic> pond) =>
    pond['current_crop_id'] as String? ??
    '${pond['id']}:${pond['stocking_date']}';
