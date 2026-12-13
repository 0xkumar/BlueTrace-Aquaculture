/// Assigns permanent numbers once to legacy local crop rows.
/// Existing numbers survive filtering, date corrections and later crops.
void ensureDemoPondCycleNumbers(List<Map<String, dynamic>> rows) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final pond = row['pond_id'];
    if (pond is! String || pond.isEmpty) {
      throw const FormatException('A saved cycle has no pond identity.');
    }
    groups.putIfAbsent(pond, () => []).add(row);
  }
  for (final cycles in groups.values) {
    final used = <int>{};
    var highest = 0;
    for (final row in cycles) {
      final value = row['cycle_number'];
      if (value == null) continue;
      if (value is! int || value < 1 || !used.add(value)) {
        throw const FormatException(
          'Saved cycle numbers could not be verified.',
        );
      }
      if (value > highest) highest = value;
    }
    final missing = cycles.where((row) => row['cycle_number'] == null).toList()
      ..sort((a, b) {
        for (final key in ['stocking_date', 'created_at', 'id']) {
          final order = '${a[key] ?? ''}'.compareTo('${b[key] ?? ''}');
          if (order != 0) return order;
        }
        return 0;
      });
    for (final row in missing) {
      row['cycle_number'] = ++highest;
    }
  }
}

int nextDemoPondCycleNumber(List<Map<String, dynamic>> rows, String pondId) {
  ensureDemoPondCycleNumbers(rows);
  var highest = 0;
  for (final row in rows.where((row) => row['pond_id'] == pondId)) {
    final number = row['cycle_number'] as int;
    if (number > highest) highest = number;
  }
  return highest + 1;
}
