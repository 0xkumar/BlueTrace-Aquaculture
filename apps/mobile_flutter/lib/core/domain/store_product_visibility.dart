bool storeProductSelectable(Map<String, dynamic> item, {DateTime? now}) {
  if ((item['remaining'] as num? ?? 0) > 0) return true;
  if (item['selection_hidden'] == true) return false;
  if (item['has_purchases'] == false && item['ever_used'] != true) return false;
  final since = DateTime.tryParse(
    item['out_of_stock_since'] as String? ?? '',
  )?.toUtc();
  if (since == null) return true;
  final month = DateTime.utc(since.year, since.month + 6);
  final lastDay = DateTime.utc(month.year, month.month + 1, 0).day;
  final expires = DateTime.utc(
    month.year,
    month.month,
    since.day > lastDay ? lastDay : since.day,
    since.hour,
    since.minute,
    since.second,
    since.millisecond,
    since.microsecond,
  );
  return !(now ?? DateTime.now()).toUtc().isAfter(expires);
}

const editableStoreCategories = [
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'Other',
];
